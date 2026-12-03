#!/usr/bin/env bash
# Session-start script for Claude Code on the web. The SessionStart hook in
# .claude/settings.json runs it on every cloud session start and resume.
#
# Cloud snapshots keep files only, not running processes, so Postgres is down
# at the start of each session. This starts it, makes sure the app's role
# exists, installs dependencies if they are out of date and loads the schema
# into the test database. It does nothing outside the cloud, and is safe to
# rerun by hand:
#
#   CLAUDE_CODE_REMOTE=true script/cloud-session.sh
#
# stdout carries exactly one status line (the hook adds stdout to Claude's
# context); progress and command output go to stderr. A failed step prints a
# "FAILED" line and still exits 0, so the session starts and the line says why.
set -Eeuo pipefail

[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || exit 0

# fd 3 is the real stdout; everything else goes to stderr.
exec 3>&1 1>&2

step="setup"
trap 'echo "cloud-session: FAILED at step \"$step\" (details on stderr)" >&3; exit 0' ERR

# Same role, password and database as CI (.github/workflows/ci.yml) and
# script/cloud-setup.sh, which creates the role once: keep the three in step.
# The role check below only guards against a cache that lacks it.
DB_USER="circle-songs"
DB_PASSWORD="password"
DB_NAME="circle-songs_test"
export DATABASE_URL="postgres://${DB_USER}:${DB_PASSWORD}@localhost:5432/${DB_NAME}"
export RAILS_ENV=test

SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo -n"

as_postgres() {
  if [ "$(id -u)" -eq 0 ]; then
    runuser -u postgres -- "$@"
  else
    sudo -n -u postgres "$@"
  fi
}

step="project directory"
cd "${CLAUDE_PROJECT_DIR:-$(dirname "$0")/..}"

step="runtime on PATH"
# Same as script/cloud-setup.sh: mise provides Ruby and Node from .tool-versions.
export PATH="$HOME/.local/bin:$PATH"
eval "$(mise activate bash)"
if ! command -v ruby >/dev/null 2>&1; then
  eval "$(mise env -s bash)"
fi
command -v ruby >/dev/null 2>&1
command -v node >/dev/null 2>&1
echo "ruby $(ruby -v | cut -d' ' -f2), node $(node -v)"

step="start postgres"
echo "Starting Postgres..."
$SUDO service postgresql start
for _ in $(seq 1 30); do
  pg_isready -q -h 127.0.0.1 -p 5432 && break
  sleep 1
done
pg_isready -h 127.0.0.1 -p 5432

step="create database role"
role_exists="$(as_postgres psql -v ON_ERROR_STOP=1 -qtAc "SELECT 1 FROM pg_roles WHERE rolname = '${DB_USER}'")"
if [ "$role_exists" != "1" ]; then
  # Superuser, like POSTGRES_USER in CI: the schema enables pg_stat_statements.
  as_postgres psql -v ON_ERROR_STOP=1 -qc "CREATE ROLE \"${DB_USER}\" LOGIN SUPERUSER PASSWORD '${DB_PASSWORD}'"
fi

step="bundle install"
bundle check >/dev/null 2>&1 || bundle install

step="yarn install"
# Same command as CI; skipped when node_modules already matches yarn.lock.
yarn check --integrity >/dev/null 2>&1 || yarn install --frozen-lockfile

step="create test database"
# Like CI: create the database, then load the schema. Not db:prepare, which
# seeds a new database, and db/seeds.rb needs ImageMagick (`magick`).
bin/rails db:create

step="load schema"
bin/rails db:schema:load

step="persist environment"
# Make the runtime and database settings available to later shell commands.
if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
  {
    echo "export PATH=\"$(dirname "$(command -v ruby)"):$(dirname "$(command -v node)"):\$PATH\""
    echo "export DATABASE_URL=\"${DATABASE_URL}\""
  } >> "$CLAUDE_ENV_FILE"
fi

echo "cloud-session: ready (postgres up, dependencies current, test schema loaded)" >&3
