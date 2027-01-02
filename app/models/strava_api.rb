require "net/http"

# Calls to Strava outside the OmniAuth connect flow.
# https://developers.strava.com/docs/authentication/ and /docs/reference/
module StravaApi
  # Strava couldn't be reached or answered with something unusable. Try again later.
  class Error < StandardError; end
  # The athlete's tokens are dead (e.g. they removed Bap in Strava's settings).
  class Unauthorized < Error; end
  # Bap used up its requests for these 15 minutes or for the day, for every athlete.
  # https://developers.strava.com/docs/rate-limits/
  class RateLimited < Error; end

  HOST = "www.strava.com"
  PER_PAGE = 200
  MAX_PAGES = 10

  # Revokes a token and, with it, every token Strava gave Bap for that athlete.
  # Strava answers 200 even for an unknown token. Returns whether it answered 200.
  def self.revoke(token)
    request = Net::HTTP::Post.new("/oauth/revoke")
    request.basic_auth(client_id, client_secret)
    request.set_form_data(token: token, token_type_hint: "refresh_token")
    response = perform(request)
    Rails.logger.warn("Strava revoke failed: HTTP #{response.code}") unless response.is_a?(Net::HTTPOK)
    response.is_a?(Net::HTTPOK)
  rescue Error => e
    Rails.logger.warn("Strava revoke failed: #{e.message}")
    false
  end

  # Swaps a refresh token for new tokens: { "access_token", "refresh_token", "expires_at" }.
  # Strava may rotate the refresh token, and the old one stops working at once.
  def self.refresh(refresh_token)
    request = Net::HTTP::Post.new("/oauth/token")
    request.set_form_data(client_id: client_id, client_secret: client_secret,
                          grant_type: "refresh_token", refresh_token: refresh_token)
    response = perform(request)
    raise RateLimited, "Strava request limit reached" if response.is_a?(Net::HTTPTooManyRequests)
    body = parse(response)
    return body.slice("access_token", "refresh_token", "expires_at") if response.is_a?(Net::HTTPOK)

    # Strava doesn't document refresh errors. A dead refresh token comes back
    # as a Fault naming the RefreshToken resource; anything else (bad client
    # credentials, outages) must not look like the athlete revoking Bap.
    if refresh_token_rejected?(body)
      raise Unauthorized, "Strava rejected the refresh token"
    else
      raise Error, "Strava token refresh failed: HTTP #{response.code} #{body.inspect.truncate(200)}"
    end
  end

  # The athlete's activities that started in (after, before), as Strava's
  # SummaryActivity hashes (distance in meters, moving_time in seconds).
  def self.activities(access_token, after:, before:)
    (1..MAX_PAGES).each_with_object([]) do |page, all|
      request = Net::HTTP::Get.new("/api/v3/athlete/activities?" +
        URI.encode_www_form(after: after.to_i, before: before.to_i, page: page, per_page: PER_PAGE))
      request["Authorization"] = "Bearer #{access_token}"
      response = perform(request)
      raise Unauthorized, "Strava rejected the access token" if response.is_a?(Net::HTTPUnauthorized)
      raise RateLimited, "Strava request limit reached" if response.is_a?(Net::HTTPTooManyRequests)
      raise Error, "Strava activities failed: HTTP #{response.code}" unless response.is_a?(Net::HTTPOK)

      batch = parse(response)
      raise Error, "Strava activities: expected a list" unless batch.is_a?(Array)
      all.concat(batch)
      break all if batch.size < PER_PAGE
    end
  end

  def self.client_id = Rails.configuration.x.strava_client_id
  def self.client_secret = Rails.configuration.x.strava_client_secret

  def self.perform(request)
    Net::HTTP.start(HOST, 443, use_ssl: true, open_timeout: 5, read_timeout: 10) { |http| http.request(request) }
  rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError => e
    raise Error, "Strava unreachable: #{e.class}: #{e.message}"
  end

  def self.parse(response)
    JSON.parse(response.body.to_s)
  rescue JSON::ParserError
    raise Error, "Strava answered HTTP #{response.code} with a body that isn't JSON"
  end

  def self.refresh_token_rejected?(body)
    body.is_a?(Hash) && Array(body["errors"]).any? { |e| e.is_a?(Hash) && e["resource"] == "RefreshToken" }
  end

  private_class_method :perform, :parse, :refresh_token_rejected?
end
