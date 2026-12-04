# bap

[![CI](https://github.com/buithehoa/bap/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/buithehoa/bap/actions/workflows/ci.yml)
![Ruby](https://img.shields.io/badge/ruby-4.0.10-CC342D?logo=ruby)
![Rails](https://img.shields.io/badge/rails-8.1.4.1-D30001?logo=rubyonrails)
[![License](https://img.shields.io/github/license/buithehoa/bap)](LICENSE)
![Last commit](https://img.shields.io/github/last-commit/buithehoa/bap)
[![Fly.io](https://img.shields.io/badge/deployed%20on-Fly.io-8B5CF6)](https://bap.fly.dev)

## Local development

SQLite files live in `storage/` (gitignored); there is no database server. Rails can run on the host or in Docker.

### Option A: Rails on the host

```bash
rvm install 4.0.10        # .ruby-version pins ruby-4.0.10
bundle install
bin/setup                 # installs gems, prepares the DB, starts bin/dev
```

Sign in with Google or Facebook. See [Sign-in setup](#sign-in-setup).

### Option B: everything in Docker

```bash
bin/docker-dev up --build                       # web (http://localhost:3000) + tailwind watcher
bin/docker-dev run --rm web bin/rails db:seed
bin/docker-dev run --rm web bin/rails test
bin/docker-dev run --rm web bin/rails console
bin/docker-dev down
```

`bin/docker-dev` is `docker compose` run with your UID and GID, so files the containers write (`tmp/`, `log/`, `app/assets/builds`) stay owned by you. After changing the `Gemfile`, run `bin/docker-dev run --rm web bundle install`.

### Tests and checks (same as CI)

```bash
bin/rails test
bin/rails test:system   # headless Chrome on the host (the dev Docker image has no Chrome)
bin/rubocop
bin/brakeman --no-pager
bin/bundler-audit
bin/importmap audit
```

## Sign-in setup

Sign-in is Google or Facebook (OmniAuth, `config/initializers/omniauth.rb`). Each provider has its own accounts: an account is keyed on the provider and its user ID, and emails are never matched across providers. Google needs an OAuth client. Facebook needs a Meta app, and its button stays hidden until `FACEBOOK_APP_ID` and `FACEBOOK_APP_SECRET` are both set.

### Google

1. In the [Google Cloud console](https://console.cloud.google.com), create a project. Under **Google Auth Platform**, set up the consent screen: audience **External**, scopes `openid`, `.../auth/userinfo.email` and `.../auth/userinfo.profile`, then **Publish app** so it's **In production**. Don't upload a logo, which triggers brand verification.
2. Under **Clients**, create a **Web application** client with these authorized redirect URIs:
   - `http://localhost:3000/auth/google_oauth2/callback`
   - `https://bap.fly.dev/auth/google_oauth2/callback`
3. Save the client ID and secret right away, since Google shows the secret only once.

Locally, put them in the gitignored `.env`:

```
GOOGLE_CLIENT_ID=xxxx.apps.googleusercontent.com
GOOGLE_CLIENT_SECRET=GOCSPX-xxxx
```

`compose.yaml` passes them to the `web` container. On the host, load them first: `set -a; source .env; set +a; bin/dev`.

In production, they're Fly secrets (the leading space keeps the command out of shell history):

```bash
 fly secrets set --stage -a bap GOOGLE_CLIENT_ID='…' GOOGLE_CLIENT_SECRET='…'   # applied on the next deploy
```

### Facebook

1. In [Meta for Developers](https://developers.facebook.com), create an app with the use case **Authenticate and request data from users with Facebook Login**, and request `email` and `public_profile`. No App Review is needed for these.
2. Under **Facebook Login → Settings**, set **Valid OAuth Redirect URIs** to `https://bap.fly.dev/auth/facebook/callback`.
3. Under **App settings → Basic**, set:
   - **App domains:** `bap.fly.dev`
   - **Privacy Policy URL:** `https://bap.fly.dev/privacy`
   - **User data deletion → Data deletion instructions URL:** `https://bap.fly.dev/privacy#delete`
   - the category, icon and contact email.
4. Switch the app to **Live** only after the privacy page update is deployed, then set the Fly secrets (the leading space keeps the command out of shell history):

   ```bash
    fly secrets set -a bap FACEBOOK_APP_ID='…' FACEBOOK_APP_SECRET='…'   # restarts the machine so the button appears
   ```

   The button stays hidden until both `FACEBOOK_APP_ID` and `FACEBOOK_APP_SECRET` are set.
5. For local development, use a separate Meta test app, which stays in Development mode, and put its ID and secret in `.env`:

   ```
   FACEBOOK_APP_ID=xxxx
   FACEBOOK_APP_SECRET=xxxx
   ```

   They load the same way as Google's: `compose.yaml` passes them to the `web` container, and on the host you run `set -a; source .env; set +a` first.

   - Meta allows `http://localhost` redirects automatically in Development mode, so don't list one.
   - In Development mode the photo shows as a silhouette.
   - The picture endpoint errors for inactive apps, or for apps that haven't completed Meta's Data Use Checkup.

### Strava

Strava isn't a way to sign in. After signing in with Google or Facebook, a user must connect Strava (Garmin later) before anything else works: until they do, every page sends them to `/connect`. That gate, and the Strava button, stay off until `STRAVA_CLIENT_ID` and `STRAVA_CLIENT_SECRET` are both set. The Strava strategy is `lib/omniauth/strategies/strava.rb`, and connections are stored in the `connections` table with their tokens encrypted (Active Record encryption, keys in `config/credentials.yml.enc`).

1. At [strava.com/settings/api](https://www.strava.com/settings/api), create the API application. Set:
   - **Website:** `https://bap.fly.dev`
   - **Authorization Callback Domain:** `bap.fly.dev`. Strava always allows `localhost` and `127.0.0.1` too, so the same app works locally.
2. Check **Athlete Capacity** on that page: it limits how many athletes can connect. Bap's is 10.
3. Put the **Client ID** and **Client Secret** in `.env` for local development:

   ```
   STRAVA_CLIENT_ID=12345
   STRAVA_CLIENT_SECRET=xxxx
   ```

4. In production, set the Fly secrets (the leading space keeps the command out of shell history). From then on, every signed-in user without a connection is sent to `/connect`:

   ```bash
    fly secrets set -a bap STRAVA_CLIENT_ID='…' STRAVA_CLIENT_SECRET='…'   # restarts the machine and turns the gate on
   ```

Bap asks for `read,activity:read_all` and refuses a connection if the athlete unticks private activities. A Strava athlete can be connected to only one Bap account. **Disconnect Strava** on the dashboard (for testing, for now) revokes Bap's access on Strava (`POST /oauth/revoke`) and deletes the connection, even if Strava doesn't confirm. The button and the "Powered by Strava" logo in `app/assets/images/strava/` are Strava's official assets; don't restyle them.

### Tests

Tests don't need any of these credentials, because they fake the providers with OmniAuth test mode (`mock_google_auth`, `mock_facebook_auth` and `mock_strava_auth` in `test/test_helpers/omniauth_test_helper.rb`). They use fixed Active Record encryption keys from `config/environments/test.rb`, so they don't need `config/master.key` either.

## Deploying to Fly.io

Configuration is in `fly.toml`: app `bap`, region `sin`, one `shared-cpu-1x` machine with 256MB and 512MB swap. The image is built from `Dockerfile`. `bin/docker-entrypoint` runs `db:prepare` on boot.

Production uses four SQLite files on the `bap_data` volume, mounted at `/rails/storage`: `production.sqlite3` for the app plus `production_cache.sqlite3`, `production_queue.sqlite3` and `production_cable.sqlite3`.

Solid Queue runs as threads inside Puma (`SOLID_QUEUE_IN_PUMA=true`, `SOLID_QUEUE_MODE=async`), so there's no separate worker machine. Auto-stop is turned off so that jobs keep running.

### First deploy (one time)

```bash
# 1. App (fails if the name `bap` is taken: change `app` in fly.toml and the commands below)
fly apps create bap

# 2. Volume for the SQLite files (one machine, one volume)
fly volumes create bap_data --region sin --size 1 --app bap

# 3. Secrets and deploy
fly secrets set RAILS_MASTER_KEY="$(cat config/master.key)" --app bap --stage
fly deploy --ha=false   # one machine; the default (--ha=true) creates two
```

Don't push to `main` before step 3 and the `FLY_API_TOKEN` secret below are done, or the CI deploy job fails.

Fly takes daily snapshots of the volume. List them with `fly volumes snapshots list <vol-id>`.

### Continuous deployment

Every push to `main` runs CI (`.github/workflows/ci.yml`). If all jobs pass, the `deploy` job runs `flyctl deploy --remote-only --ha=false`. To set it up:

```bash
fly tokens create deploy --app bap   # copy the token
gh secret set FLY_API_TOKEN          # paste it
```

### Not configured yet

- **Memory:** idle is about 130MB and about 160MB under light load in a 256MB container, measured locally. If Fly shows OOM restarts, raise `memory` in `fly.toml` to `512mb`.
