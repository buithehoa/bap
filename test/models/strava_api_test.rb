require "test_helper"

class StravaApiTest < ActiveSupport::TestCase
  setup { FakeStravaApi.passthrough = true }

  # Swaps Net::HTTP.start for the block's duration (Minitest 6 has no Object#stub).
  # Each request gets the next response in line; a response may be an exception class to raise.
  def with_strava_responses(*responses)
    sent = []
    http = Object.new
    http.define_singleton_method(:request) { |req| sent << req; responses.shift }
    start = lambda do |host, *, **, &block|
      raise responses.shift if responses.first.is_a?(Class)
      sent << host
      block.call(http)
    end
    Net::HTTP.singleton_class.alias_method(:original_start, :start)
    Net::HTTP.define_singleton_method(:start, &start)
    yield sent
  ensure
    Net::HTTP.singleton_class.alias_method(:start, :original_start)
    Net::HTTP.singleton_class.remove_method(:original_start)
  end

  def response(klass, code, body = "")
    klass.new("1.1", code.to_s, "").tap do |r|
      r.instance_variable_set(:@body, body.is_a?(String) ? body : body.to_json)
      r.instance_variable_set(:@read, true)
    end
  end

  test "revoke posts the token with the app's credentials as Basic auth" do
    with_strava_responses(response(Net::HTTPOK, 200)) do |sent|
      assert StravaApi.revoke("refresh-one")
      host, request = sent
      assert_equal "www.strava.com", host
      assert_equal "/oauth/revoke", request.path
      assert_equal "Basic #{Base64.strict_encode64("test-strava-client-id:test-strava-client-secret")}", request["Authorization"]
      assert_equal "token=refresh-one&token_type_hint=refresh_token", request.body
    end
  end

  test "revoke is false when Strava errors or can't be reached" do
    with_strava_responses(response(Net::HTTPServiceUnavailable, 503)) { assert_not StravaApi.revoke("t") }
    with_strava_responses(SocketError) { assert_not StravaApi.revoke("t") }
  end

  test "refresh posts the refresh token with the client credentials in the body" do
    tokens = { "token_type" => "Bearer", "access_token" => "a2", "refresh_token" => "r2", "expires_at" => 1_800_000_000, "expires_in" => 21_600 }
    with_strava_responses(response(Net::HTTPOK, 200, tokens)) do |sent|
      assert_equal({ "access_token" => "a2", "refresh_token" => "r2", "expires_at" => 1_800_000_000 }, StravaApi.refresh("r1"))
      request = sent.last
      assert_equal "/oauth/token", request.path
      assert_equal "client_id=test-strava-client-id&client_secret=test-strava-client-secret&grant_type=refresh_token&refresh_token=r1", request.body
    end
  end

  test "refresh treats a rejected refresh token as revoked" do
    fault = { "message" => "Bad Request", "errors" => [ { "resource" => "RefreshToken", "field" => "refresh_token", "code" => "invalid" } ] }
    with_strava_responses(response(Net::HTTPBadRequest, 400, fault)) do
      assert_raises(StravaApi::Unauthorized) { StravaApi.refresh("dead") }
    end
  end

  test "refresh treats bad app credentials and outages as errors, not a revoked athlete" do
    bad_client = { "message" => "Bad Request", "errors" => [ { "resource" => "Application", "field" => "client_id", "code" => "invalid" } ] }
    [ response(Net::HTTPBadRequest, 400, bad_client), response(Net::HTTPUnauthorized, 401, "{}"),
      response(Net::HTTPBadGateway, 502, "<html>"), Net::ReadTimeout, EOFError ].each do |answer|
      with_strava_responses(answer) do
        error = assert_raises(StravaApi::Error) { StravaApi.refresh("r") }
        assert_not_kind_of StravaApi::Unauthorized, error
      end
    end
  end

  test "activities asks for the time window with the access token, page by page" do
    full_page = Array.new(StravaApi::PER_PAGE) { { "sport_type" => "Run" } }
    with_strava_responses(response(Net::HTTPOK, 200, full_page), response(Net::HTTPOK, 200, [ { "sport_type" => "Ride" } ])) do |sent|
      activities = StravaApi.activities("tok", after: Time.zone.at(1_000), before: Time.zone.at(2_000))
      assert_equal StravaApi::PER_PAGE + 1, activities.size
      requests = sent.grep(Net::HTTP::Get)
      assert_equal [ "/api/v3/athlete/activities?after=1000&before=2000&page=1&per_page=200",
                     "/api/v3/athlete/activities?after=1000&before=2000&page=2&per_page=200" ], requests.map(&:path)
      assert_equal "Bearer tok", requests.first["Authorization"]
    end
  end

  test "429 means the request limit is reached, an outage doesn't" do
    calls = [ -> { StravaApi.activities("t", after: 0, before: 1) }, -> { StravaApi.refresh("r") } ]
    calls.each do |call|
      with_strava_responses(response(Net::HTTPTooManyRequests, 429, { "message" => "Rate Limit Exceeded" })) do
        assert_raises(StravaApi::RateLimited, &call)
      end
      with_strava_responses(response(Net::HTTPBadGateway, 502, "<html>")) do
        assert_not_kind_of StravaApi::RateLimited, assert_raises(StravaApi::Error, &call)
      end
    end
  end

  test "activities: 401 means the token is dead, anything else is an error" do
    with_strava_responses(response(Net::HTTPUnauthorized, 401, { "message" => "Authorization Error" })) do
      assert_raises(StravaApi::Unauthorized) { StravaApi.activities("t", after: 0, before: 1) }
    end
    [ response(Net::HTTPTooManyRequests, 429, { "message" => "Rate Limit Exceeded" }),
      response(Net::HTTPOK, 200, "not json"), response(Net::HTTPOK, 200, { "unexpected" => 1 }),
      Errno::ECONNRESET ].each do |answer|
      with_strava_responses(answer) do
        error = assert_raises(StravaApi::Error) { StravaApi.activities("t", after: 0, before: 1) }
        assert_not_kind_of StravaApi::Unauthorized, error
      end
    end
  end
end
