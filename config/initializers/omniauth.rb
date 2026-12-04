# Tests get dummy credentials so the real (non-mock) request phase can run.
# .presence: compose sets these to "" when .env doesn't define them.
google_client_id = ENV["GOOGLE_CLIENT_ID"].presence || ("test-client-id" if Rails.env.test?)
google_client_secret = ENV["GOOGLE_CLIENT_SECRET"].presence || ("test-client-secret" if Rails.env.test?)
facebook_app_id = ENV["FACEBOOK_APP_ID"].presence || ("test-app-id" if Rails.env.test?)
facebook_app_secret = ENV["FACEBOOK_APP_SECRET"].presence || ("test-app-secret" if Rails.env.test?)
strava_client_id = ENV["STRAVA_CLIENT_ID"].presence || ("test-strava-client-id" if Rails.env.test?)
strava_client_secret = ENV["STRAVA_CLIENT_SECRET"].presence || ("test-strava-client-secret" if Rails.env.test?)

# Facebook is registered (and routed) only when both its app ID and secret are configured.
facebook_enabled = facebook_app_id.present? && facebook_app_secret.present?
Rails.application.config.x.sign_in_providers = [ "google_oauth2", ("facebook" if facebook_enabled) ].compact

# Strava is a connection on a signed-in user, not a sign-in provider. Until its
# client ID and secret are set, it isn't registered and nobody is asked to connect.
strava_enabled = strava_client_id.present? && strava_client_secret.present?
Rails.application.config.x.strava_enabled = strava_enabled
Rails.application.config.x.strava_client_id = strava_client_id
Rails.application.config.x.strava_client_secret = strava_client_secret
require Rails.root.join("lib/omniauth/strategies/strava").to_s

Rails.application.config.middleware.use OmniAuth::Builder do
  provider :google_oauth2, google_client_id, google_client_secret, scope: "email,profile"
  provider :facebook, facebook_app_id, facebook_app_secret, scope: "email", info_fields: "name,email", image_size: "normal" if facebook_enabled
  provider :strava, strava_client_id, strava_client_secret, scope: "read,activity:read_all" if strava_enabled
end

# Log through Rails (log/test.log in tests) instead of OmniAuth's own stdout logger.
OmniAuth.config.logger = Rails.logger

# Redirect to /auth/failure in development too, instead of raising.
OmniAuth.config.failure_raise_out_environments = []

# OmniAuth builds the callback URL it sends to the provider from the request's
# Host header, which can be forged. Only accept the hosts this app runs on.
OmniAuth.config.allowed_hosts =
  if Rails.env.production?
    [ ENV.fetch("APP_HOST", "bap.fly.dev") ]
  else
    [ "localhost", "127.0.0.1", "www.example.com" ] # www.example.com is the integration test host
  end
