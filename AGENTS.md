# AGENTS.md

This file provides guidance to AI coding agents (Claude Code, Codex, etc.) when working with code in this repository.

Setup, local dev (host or Docker), CI checks and the Fly.io first-deploy runbook are in `README.md`. Read it rather than duplicating it here. This file covers what the README doesn't.

Machine-specific notes (account names, local paths) live in `AGENTS.local.md` next to this file. It is gitignored and may not exist. Read it if it does.

@AGENTS.local.md

## Environment gotchas

- **Ruby comes from rvm, not mise.** `.ruby-version` is `ruby-4.0.10`. A non-interactive tool shell can resolve `ruby`/`bundle` to a mise shim that errors with "No version is set for shim: ruby". Run Ruby commands via `bash -ilc 'cd <repo> && …'` or `~/.rvm/rubies/ruby-4.0.10/bin/ruby`.
- **More than one `gh` account may be logged in.** If `gh` gets HTTP 403 on this repo, the active account has no access to it. Use the account that owns the repo (the owner in `git remote get-url origin`): prefix repo commands with `GH_TOKEN="$(gh auth token --user <owner>)"`, or run `gh auth switch --user <owner>`. `gh auth status` lists the logged-in accounts, and `AGENTS.local.md` may name them. `git push` goes over SSH and isn't affected.
- **Every push to `main` deploys to production.** The `deploy` job in `.github/workflows/ci.yml` runs after all CI jobs pass. Use a branch + PR unless the user says to work on `main`.

## Commands

```bash
bin/rails test                                   # unit/integration tests
bin/rails test test/controllers/home_controller_test.rb:12   # single test by file:line
bin/rails test -n "/signed-in/"                  # tests matching a name pattern
bin/rails test:system                            # headless Chrome on the host (not in the dev Docker image)
bin/rubocop                                      # style (rubocop-rails-omakase)
bin/brakeman --no-pager; bin/bundler-audit; bin/importmap audit   # CI security scans
bin/docker-dev run --rm web bin/rails test       # tests inside the dev container
```

## Architecture: things that span several files

- **Four SQLite databases on one volume.** Production uses `storage/production.sqlite3` (primary), `production_cache.sqlite3`, `production_queue.sqlite3` and `production_cable.sqlite3`, all on the Fly volume `bap_data` mounted at `/rails/storage`. The Solid gems point at them via `config/cache.yml`, `config/environments/production.rb` (`solid_queue.connects_to`) and `config/cable.yml`. Their schemas live in `db/{cache,queue,cable}_schema.rb`, not in `db/migrate`. `config/database.yml` doesn't read `DATABASE_URL`, but Rails would let a leftover `DATABASE_URL` override it, so don't set one.
- **Solid Queue runs inside Puma as threads.** `config/puma.rb` loads the `solid_queue` plugin when `SOLID_QUEUE_IN_PUMA` is set, and `SOLID_QUEUE_MODE=async` (set in `fly.toml`) avoids forking. This keeps the app on a single 256MB Fly machine; auto-stop is off so jobs keep running. Recurring jobs are in `config/recurring.yml`. The queue DB pool is fixed at 8 (`max_connections` in `config/database.yml`) for async mode, with 3 worker threads (`config/queue.yml`). Production must stay at one machine (`fly deploy --ha=false`), or there will be two job supervisors, and the volume is per machine, so a second machine would get its own empty databases.
- **Production request path:** Fly edge → Thruster on `HTTP_PORT=8080` (non-root can't bind :80 on Fly) → Puma on 3000. `bin/docker-entrypoint` runs `db:prepare` on boot; there is no `release_command`. `assume_ssl` + `force_ssl` are on, and `/up` is excluded from the SSL redirect for Fly health checks.
- **Two Dockerfiles.** `Dockerfile` is the production image (the Fly build). `Dockerfile.dev` + `compose.yaml` form the dev stack: `web` and a `css` Tailwind watcher. The source is bind-mounted and containers run as the host UID/GID, passed by `bin/docker-dev`.
- **Authentication** is Google and Facebook through OmniAuth (`config/initializers/omniauth.rb`, credentials from `GOOGLE_CLIENT_ID`/`GOOGLE_CLIENT_SECRET` and `FACEBOOK_APP_ID`/`FACEBOOK_APP_SECRET`), on top of Rails 8's `generate authentication` sessions. Facebook is registered, and its button shown, only when both `FACEBOOK_APP_ID` and `FACEBOOK_APP_SECRET` are set (tests always get dummy credentials, so Facebook is always enabled there); `Rails.configuration.x.sign_in_providers` lists the enabled providers and constrains the callback route `auth/:provider/callback`. The home page's buttons POST to `/auth/<provider>` with Turbo off. The callback is `SessionsController#create`, which signs in through `User.from_omniauth!`, and the first sign-in creates the account. Users are keyed on `(provider, uid)` (`google_oauth2` or `facebook`), so each provider gets separate accounts and email is never used to match them. `from_omniauth!` refreshes `name`, `email_address` and `image_url` on every sign-in, nil included. `email_address` is nullable and not unique. Google rejects an unverified email; Facebook may send none and is always let in. The `Authentication` concern requires login everywhere, so public actions must call `allow_unauthenticated_access`. Signed-out requests redirect to the home page with "Sign in to continue.", and after sign-in the user returns there or lands on `/dashboard`. `HomeController#index` also calls `resume_session` so the page can show signed-in state. Admins will be a separate model with their own login, not a role on `users`. Tests sign in with `sign_in_as(user)` (`test/test_helpers/session_test_helper.rb`) or fake the providers with `mock_google_auth` and `mock_facebook_auth` (`test/test_helpers/omniauth_test_helper.rb`).
- **Strava is a connection, never a sign-in.** `ConnectionRequired` (included after `Authentication`) sends a signed-in user with no `Connection` to `/connect`, so every page needs one unless it calls `allow_unconnected_access` (privacy, sessions, connections). Signed-out visitors pass through, so public pages stay public. The gate is on only when `Rails.configuration.x.strava_enabled` (both `STRAVA_CLIENT_ID` and `STRAVA_CLIENT_SECRET` set; tests always get dummies). The strategy is `lib/omniauth/strategies/strava.rb` (`lib/omniauth` is ignored by Zeitwerk and required by the OmniAuth initializer). Its callback `auth/strava/callback` goes to `ConnectionsController#create`, and its failures go through `SessionsController#failure` back to `/connect`. `connections` is unique on `(user_id, provider)` and `(provider, uid)`, so a Strava athlete belongs to one Bap user. Tokens are encrypted with Active Record encryption: keys are in `config/credentials.yml.enc` (production uses `RAILS_MASTER_KEY`), and the test env sets fixed keys in `config/environments/test.rb` because CI has no master key. Fixtures in `test/fixtures/connections.yml` connect `users(:one)`, `(:two)` and `(:facebook_no_email)`; `users(:not_connected)` has none. Tests fake Strava with `mock_strava_auth`. `DELETE /connections/strava` (`ConnectionsController#destroy`) revokes the token through `StravaApi.revoke` and deletes the connection even if Strava doesn't answer; tests swap `StravaApi.revoke` out so nothing calls Strava.
- **Frontend:** importmap + Propshaft + Hotwire. Tailwind v4 compiles `app/assets/tailwind/application.css` into `app/assets/builds/`; `bin/dev` runs the watcher on the host.

## Conventions

- **Gemfile pins:** every gem uses a patch-level pessimistic pin matching `Gemfile.lock` (`gem "sqlite3", "~> 2.10.2"`). Keep that style when adding gems. Moving to a new minor/major version means editing the constraint.
- **Ruby version** appears in `.ruby-version`, `Dockerfile`, `Dockerfile.dev` and the README badge. Change all of them together.
- `docs/superpowers/` (design/plan docs) is gitignored on purpose.
