require "omniauth-oauth2"

module OmniAuth
  module Strategies
    # Strava's OAuth (https://developers.strava.com/docs/authentication/).
    # Bap uses it only to connect a signed-in user's Strava account, never to sign in.
    class Strava < OmniAuth::Strategies::OAuth2
      option :name, "strava"

      option :client_options,
             site: "https://www.strava.com",
             authorize_url: "https://www.strava.com/oauth/authorize",
             token_url: "https://www.strava.com/oauth/token",
             # Strava wants client_id and client_secret in the token request body, not Basic auth.
             auth_scheme: :request_body

      # Always show the consent screen, so someone who unticked private
      # activities, and was refused, gets to tick it on the next try.
      option :authorize_params, { approval_prompt: "force" }

      # The token response carries the athlete, so no extra API call is needed.
      uid { athlete["id"].to_s }

      info { { name: [ athlete["firstname"], athlete["lastname"] ].compact.join(" ").presence } }

      # The athlete can untick scopes on Strava's consent screen. The callback's
      # scope parameter says what they actually granted (comma-separated).
      extra { { "granted_scopes" => request.params["scope"].to_s.split(/[,\s]+/) } }

      def athlete
        access_token.params["athlete"] || {}
      end
    end
  end
end
