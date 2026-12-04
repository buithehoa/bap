require "net/http"

# Calls to Strava outside the OmniAuth connect flow.
# https://developers.strava.com/docs/authentication/
module StravaApi
  REVOKE_URL = URI("https://www.strava.com/oauth/revoke")

  # Revokes a token and, with it, every token Strava gave Bap for that athlete.
  # Strava answers 200 even for an unknown token. Returns whether it answered 200.
  def self.revoke(token)
    request = Net::HTTP::Post.new(REVOKE_URL)
    request.basic_auth(Rails.configuration.x.strava_client_id, Rails.configuration.x.strava_client_secret)
    request.set_form_data(token: token, token_type_hint: "refresh_token")

    response = Net::HTTP.start(REVOKE_URL.host, REVOKE_URL.port, use_ssl: true, open_timeout: 5, read_timeout: 10) do |http|
      http.request(request)
    end
    Rails.logger.warn("Strava revoke failed: HTTP #{response.code}") unless response.is_a?(Net::HTTPOK)
    response.is_a?(Net::HTTPOK)
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
    Rails.logger.warn("Strava revoke failed: #{e.class}: #{e.message}")
    false
  end
end
