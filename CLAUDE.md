# CircleSongs

> **Note:** Keep this file up to date. When new patterns, models, conventions, or architectural decisions emerge during development, update the relevant sections here.

Online song repository for circle singing communities. Public-facing catalog of songs with recordings, lyrics, chords, and educational content. Admin interface via ActiveAdmin.

## Stack

- Ruby 4.0.7 / Rails 8.1
- Node 24.21.0 (LTS) / Yarn 1.22
- PostgreSQL (UUID primary keys everywhere)
- RSpec (test framework)
- Vite + Stimulus + Bootstrap 5 / Bootswatch
- Devise (auth, admin-only) + ActiveAdmin (admin UI)
- Haml (views)
- SCSS with CSS custom properties (design tokens)

## Domain Model

- **Song** — the core model. Has title (unique), lyrics, chords (ChordPro format), description, translation. FriendlyId slugs. `featured` boolean. Belongs to composer. HABTM categories, languages. Has many recordings, song_chord_forms, tags (themes via acts-as-taggable-on). Ransack search enabled.
- **Recording** — belongs to song. Supports SoundCloud, YouTube, Spotify, Bandcamp embeds via `external_media_url`. Has `source` detection and `formatted_external_media_url` for embedding. Ordered by position.
- **Composer** — has many songs (counter cache). Name, URL, description.
- **Category** — HABTM songs. Has `restricted` flag (password-protected categories like "Sacred").
- **Language** — HABTM songs.
- **ChordForm** — chord fingering diagrams. Linked to songs via SongChordForm (positioned join model).
- **User** — Devise auth. `admin` boolean for admin access.
- **Password** — name/value store for restricted category access.
- **Vocabulary** — text/translation pairs (Quechua vocabulary page).
- **Playlist** — ordered collection of recordings.

## Architecture

- **Public site**: Songs browsing/search, category filtering, playlists, static content pages (Quechua, Ikaros, learning resources, etc.).
- **Admin**: ActiveAdmin at `/admin` — full CRUD for all models. Devise auth scoped to admin users.
- **Restricted categories**: Password-gated via `RestrictedCategorySessionsController` (stored in session). The "Sacred" category requires a password.
- **Feature flags**: Flipper (ActiveRecord adapter), UI at `/admin/flipper`.
- **Search**: Ransack on songs (by title, composer, language, etc.).
- **Pagination**: Kaminari with custom Haml partials.
- **Chords**: ChordPro format parsed via `chordpro` gem, rendered as HTML. Chord diagram rendering via `vexchords` JS library.
- **Forms**: `MailForm`-based contact form and broken link report form.

## Frontend

- **Vite** (`vite_rails`) bundles JS/CSS — entry points in `app/frontend/entrypoints/`
- **Stimulus** controllers in `app/frontend/js/controllers/` with HMR via `vite-plugin-stimulus-hmr`
- **SCSS** in `app/frontend/scss/` — layered architecture with `@layer` cascade:
  - `_tokens.scss` — CSS custom properties (colors, typography, layout)
  - `_base.scss` — element defaults
  - `_layout.scss` — structural layout
  - `_pages.scss` — page-specific styles
  - `_utilities.scss` — utility classes
- **Design tokens**: Named color palette (daybreak-linen, moonlight-mist, warm-stone, crystaline-gold, ember-bronze, forest-smoke-green, midnight-teal, celestial-night-blue, temple-charcoal, aged-copper). Typography: Cormorant (headings), Alegreya Sans / Alegreya Sans SC (body/h3).
- **jQuery** injected globally via Rollup plugin (legacy dependency for ActiveAdmin/jQuery UI)
- **Bootstrap 5** + Bootswatch theme
- **Font Awesome Free** for icons
- **tom-select** for enhanced select inputs

## Development Guidelines

- **Always write specs.** Prefer TDD — write the test first, watch it fail, then implement.
- **Run `bundle exec rubocop` before finishing work.**
- **Views use Haml**, not ERB.
- **All IDs are UUIDs** — never use integer IDs.
- **Node stays on LTS releases** — don't move to a new Node major until it reaches LTS. Keep `package.json` engines, `.tool-versions`, and CI in sync.

### Git Commits

- Sentence case, present tense imperative: "Add feature", "Fix bug", "Update styling"
- Headline <= 70 characters

## Commands

```sh
bin/dev                       # start dev server (foreman: rails + vite)
bin/rails server              # start rails only
bin/vite dev                  # start vite dev server only
bundle exec rspec             # run full test suite
bundle exec rspec spec/models # run model specs only
bundle exec rubocop           # lint
bin/rails db:migrate          # run migrations
bin/rails db:schema:load      # load schema (faster for fresh setup)
docker compose up -d          # start postgres 18
```

## Test Conventions

- RSpec with fixtures (in `spec/fixtures/`)
- Spec directories: `models/`, `requests/`, `system/`, `helpers/`
- Devise test helpers included
- Shoulda matchers for model validations
- Capybara + headless Chrome for system tests
- SimpleCov for coverage

## Cloud sessions

In Claude Code on the web, tests use the image's local PostgreSQL, not `docker compose`.
A `SessionStart` hook in `.claude/settings.json` runs `script/cloud-session.sh` on every
session start and resume: it starts Postgres, creates the `circle-songs` role, installs
gems and JS packages if needed and creates the test database and runs
`RAILS_ENV=test bin/rails db:schema:load`, as CI does (never `db:prepare`: it seeds, and the
seeds need ImageMagick, which the image lacks). It does
nothing outside the cloud (`CLAUDE_CODE_REMOTE` must be `true`). Its one stdout line
says it finished or which step failed. If the database is down, run it by hand:

```sh
CLAUDE_CODE_REMOTE=true script/cloud-session.sh
```

The commands CI runs (`DATABASE_URL` is `postgres://circle-songs:password@localhost:5432/circle-songs_test`;
the hook exports it for the session):

```sh
# Unit and request specs (the `test` job; run `yarn install --frozen-lockfile`,
# `bin/rails db:schema:load` and `bundle exec vite build` first)
RAILS_ENV=test bundle exec rspec --exclude-pattern 'spec/system/**/*_spec.rb'

# System specs (the `system-test` job; same prerequisites, plus Chrome)
RAILS_ENV=test BROWSER=headless_chrome bundle exec rspec spec/system
```

## Maintenance Page

Heroku's router serves a static page while `heroku maintenance:on` is active, and
requests never reach the dynos — so the page **cannot** be served from this app.
The source lives at `maintenance/index.html` and is published to S3 with
`bin/rails maintenance:publish`; Heroku uses it via the `MAINTENANCE_PAGE_URL`
config var. Keep it self-contained (inline CSS, inlined logo, absolute URLs) —
anything it links to on `medicinesongs.net` is unreachable during maintenance.

Publish **immediately before** `heroku maintenance:on`: the task stamps the current
time into the page so it can report when maintenance began. A stamp older than six
hours is ignored and the line is hidden, rather than showing a stale time.

## Deployment

- GitHub Actions CI: PostgreSQL 18 service, RSpec + Vite build
- Heroku deployment (triggered on main branch push after CI passes)
- Auto-merge (`.github/workflows/auto-merge.yml`) uses the `AUTO_MERGE_TOKEN` secret (Actions and
  Dependabot). Merges made with `GITHUB_TOKEN` start no workflows, so CI and the deploy never run.
- `app.json` for Heroku config
