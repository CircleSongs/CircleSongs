#!/usr/bin/env bash
# Setup script for Claude Code on the web. The environment's own setup script
# runs this file from the checkouts' parent directory (bash CircleSongs/script/cloud-setup.sh);
# it is not pasted into the environment's Setup script field. It can also be run
# by hand in a cloud session. The result is cached in the environment snapshot,
# so it changes to the repo root first. Safe to run repeatedly.
#
# This is the one-off provisioning step: runtimes, dependencies and a loaded
# test database. Services are not running in later sessions (snapshots keep
# files, not processes); script/cloud-session.sh, run by the SessionStart hook,
# starts Postgres again each session.
#
# Network hosts the environment must allow (one per line):
#   mise.run                         mise installer
#   mise.jdx.dev                     mise binary mirror
#   mise-versions.jdx.dev            mise version lists and attestation lookups
#   github.com                       mise fallback download, Ruby builds (jdx/ruby)
#   api.github.com                   mise attestation lookups
#   release-assets.githubusercontent.com   GitHub release downloads redirect here
#   *.githubusercontent.com          older redirect and raw files mise may read
#   tuf-repo-cdn.sigstore.dev        mise verifies downloads (Sigstore trust root)
#   tuf-repo.github.com              mise verifies downloads (GitHub trust root)
#   nodejs.org                       Node archive, checksums and signature
#   rubygems.org                     bundler, gems
#   index.rubygems.org               bundler index (older clients)
#   registry.yarnpkg.com             packages in yarn.lock
#   registry.npmjs.org               npm install -g yarn
#   cache.ruby-lang.org              only if mise has to compile Ruby (no prebuilt)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Same role, password and database as CI (.github/workflows/ci.yml) and
# script/cloud-session.sh: keep the three in step.
DB_USER="circle-songs"
DB_PASSWORD="password"
DB_NAME="circle-songs_test"
DATABASE_URL="postgres://${DB_USER}:${DB_PASSWORD}@localhost:5432/${DB_NAME}"

if ! command -v mise >/dev/null 2>&1; then
  curl -fsSL https://mise.run | sh
  export PATH="$HOME/.local/bin:$PATH"
fi

# Ruby and Node versions are read at run time from .tool-versions; none are
# hard-coded. Shims go first on PATH for every shell, login or not, ahead of
# any runtime the image ships: profile.d covers login shells, the
# /usr/local/bin links cover the non-login shells scheduled runs use.
mise trust --quiet .
mise install --yes
eval "$(mise activate bash --shims)"

# Yarn 1 (what CI's `yarn install --frozen-lockfile` uses) is not part of the
# Node install, so add it to the mise-managed Node.
mise which yarn >/dev/null 2>&1 || npm install -g yarn@1
mise reshim

shims="$HOME/.local/share/mise/shims"
if [ -d /etc/profile.d ] && [ -w /etc/profile.d ]; then
  echo 'export PATH="$HOME/.local/share/mise/shims:$HOME/.local/bin:$PATH"' > /etc/profile.d/zz-mise.sh
fi
if [ -w /usr/local/bin ]; then
  for b in ruby gem bundle bundler rake irb erb node npm npx yarn yarnpkg; do
    if [ -e "$shims/$b" ]; then ln -sf "$shims/$b" "/usr/local/bin/$b"; fi
  done
  ln -sf "$(command -v mise)" /usr/local/bin/mise
fi

# The repo's own dependency commands, as in CI.
gem install bundler --conservative \
  -v "$(awk '/^BUNDLED WITH/ { getline; print $1 }' Gemfile.lock)"
bundle install
yarn install --frozen-lockfile

# Use the image's local Postgres in place of the repo's Docker setup, with
# CI's role and password. Load the test schema now so it is in the
# snapshot, then stop Postgres: processes do not survive, and
# script/cloud-session.sh starts it each session.
if command -v pg_ctlcluster >/dev/null 2>&1 && [ "$(id -u)" = 0 ]; then
  trap 'service postgresql stop >/dev/null 2>&1 || true' EXIT
  service postgresql start
  for _ in $(seq 1 30); do
    pg_isready -q -h 127.0.0.1 -p 5432 && break
    sleep 1
  done
  pg_isready -h 127.0.0.1 -p 5432

  # Superuser, like POSTGRES_USER in CI: the schema enables pg_stat_statements.
  runuser -u postgres -- psql -v ON_ERROR_STOP=1 -q <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '${DB_USER}') THEN
    CREATE ROLE "${DB_USER}" LOGIN SUPERUSER PASSWORD '${DB_PASSWORD}';
  ELSE
    ALTER ROLE "${DB_USER}" LOGIN SUPERUSER PASSWORD '${DB_PASSWORD}';
  END IF;
END
\$\$;
SQL

  # Like CI: create the database, then load the schema. Not db:prepare, which
  # seeds a new database, and db/seeds.rb needs ImageMagick (`magick`).
  RAILS_ENV=test DATABASE_URL="$DATABASE_URL" bin/rails db:create
  RAILS_ENV=test DATABASE_URL="$DATABASE_URL" bin/rails db:schema:load
  service postgresql stop
else
  echo "cloud-setup.sh: no local Postgres or not root; skipped database setup" >&2
fi

echo "cloud-setup.sh: CircleSongs done"
