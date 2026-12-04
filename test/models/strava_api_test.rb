require "test_helper"

class StravaApiTest < ActiveSupport::TestCase
  # Minitest 6 has no Object#stub, so swap Net::HTTP.start for the block's duration.
  def with_http_start(replacement)
    Net::HTTP.singleton_class.alias_method(:original_start, :start)
    Net::HTTP.define_singleton_method(:start, &replacement)
    yield
  ensure
    Net::HTTP.singleton_class.alias_method(:start, :original_start)
    Net::HTTP.singleton_class.remove_method(:original_start)
  end

  test "revoke posts the token with the app's credentials as Basic auth" do
    sent = host = nil
    http = Object.new
    http.define_singleton_method(:request) { |req| sent = req; Net::HTTPOK.new("1.1", "200", "OK") }
    start = ->(h, *, **, &block) { host = h; block.call(http) }
    with_http_start(start) do
      assert StravaApi.revoke("refresh-one")
    end
    assert_equal "www.strava.com", host
    assert_equal "/oauth/revoke", sent.path
    assert_equal "Basic #{Base64.strict_encode64("test-strava-client-id:test-strava-client-secret")}", sent["Authorization"]
    assert_equal "token=refresh-one&token_type_hint=refresh_token", sent.body
  end

  test "revoke is false when Strava answers with an error" do
    http = Object.new
    http.define_singleton_method(:request) { |_| Net::HTTPServiceUnavailable.new("1.1", "503", "Unavailable") }
    with_http_start(->(*, **, &block) { block.call(http) }) do
      assert_not StravaApi.revoke("t")
    end
  end

  test "revoke is false when Strava can't be reached" do
    with_http_start(->(*, **) { raise SocketError, "no network" }) do
      assert_not StravaApi.revoke("t")
    end
  end
end
