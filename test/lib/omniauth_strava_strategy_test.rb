require "test_helper"

# The controller tests fake Strava through OmniAuth test mode, which skips the
# strategy's callback. This checks what it reads from Strava's real responses.
class OmniauthStravaStrategyTest < ActiveSupport::TestCase
  setup do
    @strategy = OmniAuth::Strategies::Strava.new(->(_env) { [ 200, {}, [] ] }, "client-id", "client-secret")
    # The token response shape from developers.strava.com/docs/authentication.
    @strategy.access_token = OAuth2::AccessToken.from_hash(@strategy.client,
      "token_type" => "Bearer", "expires_at" => 1_800_000_000, "expires_in" => 21_600,
      "refresh_token" => "refresh", "access_token" => "access",
      "athlete" => { "id" => 134815, "firstname" => "Jane", "lastname" => "Runner" })
  end

  def callback_with(query)
    @strategy.instance_variable_set(:@env, Rack::MockRequest.env_for("/auth/strava/callback?#{query}"))
    @strategy.instance_variable_set(:@request, nil) # OmniAuth memoizes the request
  end

  test "the athlete id is the uid" do
    assert_equal "134815", @strategy.uid
    assert_equal "Jane Runner", @strategy.info[:name]
  end

  test "tokens and expiry come from the token response" do
    assert_equal({ "token" => "access", "refresh_token" => "refresh", "expires_at" => 1_800_000_000, "expires" => true }, @strategy.credentials)
  end

  test "granted scopes come from the callback's comma-separated scope" do
    callback_with "code=c&state=s&scope=read,activity:read_all"
    assert_equal %w[ read activity:read_all ], @strategy.extra["granted_scopes"]

    callback_with "code=c&state=s&scope=read"
    assert_equal %w[ read ], @strategy.extra["granted_scopes"]

    callback_with "code=c&state=s"
    assert_equal [], @strategy.extra["granted_scopes"]
  end

  test "talks to strava.com and sends the client secret in the request body" do
    client = @strategy.client
    assert_equal "https://www.strava.com/oauth/authorize", client.authorize_url
    assert_equal "https://www.strava.com/oauth/token", client.token_url
    assert_equal :request_body, client.options[:auth_scheme]
  end
end
