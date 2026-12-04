require "test_helper"

class ConnectionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:not_connected) }

  test "signed out visitors are sent home to sign in" do
    get connect_path
    assert_redirected_to root_path
  end

  test "a signed-in user without a connection is kept on the connect page" do
    sign_in_as @user
    [ dashboard_path, root_path ].each do |path|
      get path
      assert_redirected_to connect_path
    end
  end

  test "the connect page shows Strava's button and a Garmin placeholder" do
    sign_in_as @user
    get connect_path
    assert_response :success
    assert_select "form[action=?][method=post][data-turbo=false] button img[alt=?][src*=?]", "/auth/strava", "Connect with Strava", "connect_with_strava_orange"
    assert_select "button#garmin-coming-soon[disabled]", text: /Garmin Connect™/
    assert_select "button#garmin-coming-soon img[src*=?][height=88]", "garmin_connect_tile"
    assert_select "form[action=?] button", session_path, text: "Sign out"
  end

  test "a user without a connection can still sign out and read the privacy policy" do
    sign_in_as @user
    get privacy_path
    assert_response :success
    delete session_path
    assert_redirected_to root_path
  end

  test "a connected user is sent from the connect page to the dashboard" do
    sign_in_as users(:one)
    get connect_path
    assert_redirected_to dashboard_path
  end

  test "connecting Strava stores the athlete and encrypted tokens, then opens the dashboard" do
    sign_in_as @user
    expires_at = 6.hours.from_now.to_i
    mock_strava_auth(uid: "2001", token: "tok", refresh_token: "ref", expires_at: expires_at)

    assert_difference("Connection.count", 1) { get "/auth/strava/callback" }
    assert_redirected_to dashboard_url

    connection = @user.connections.sole
    assert_equal [ "strava", "2001", "tok", "ref", expires_at, "read,activity:read_all" ],
                 [ connection.provider, connection.uid, connection.access_token, connection.refresh_token, connection.expires_at.to_i, connection.scope ]
    raw = Connection.connection.select_value("SELECT access_token FROM connections WHERE id = #{connection.id}")
    assert_not_includes raw, "tok"

    get dashboard_path
    assert_response :success
    assert_select "img#powered-by-strava[alt=?]", "Powered by Strava"
  end

  test "after connecting, returns to the page the gate stopped" do
    sign_in_as @user
    get dashboard_path(from: "x")
    mock_strava_auth(uid: "2001")
    get "/auth/strava/callback"
    assert_redirected_to dashboard_url(from: "x")
  end

  test "connecting again refreshes the tokens of the existing connection" do
    sign_in_as users(:one)
    mock_strava_auth(uid: connections(:one_strava).uid, token: "new-tok")
    assert_no_difference("Connection.count") { get "/auth/strava/callback" }
    assert_equal "new-tok", connections(:one_strava).reload.access_token
  end

  test "unticking private activities on Strava is refused" do
    sign_in_as @user
    mock_strava_auth(uid: "2001", granted_scopes: %w[ read activity:read ])
    assert_no_difference("Connection.count") { get "/auth/strava/callback" }
    assert_redirected_to connect_path
    assert_equal "Please allow Bap to view all your activities, including private ones.", flash[:alert]
  end

  test "a Strava athlete already connected to another Bap user is refused" do
    sign_in_as @user
    mock_strava_auth(uid: connections(:one_strava).uid, token: "stolen")
    assert_no_difference("Connection.count") { get "/auth/strava/callback" }
    assert_redirected_to connect_path
    assert_equal "This Strava account is already connected to another Bap account.", flash[:alert]
    assert_equal "access-one", connections(:one_strava).reload.access_token
  end

  test "cancelling on Strava returns to the connect page" do
    sign_in_as @user
    OmniAuth.config.mock_auth[:strava] = :access_denied
    get "/auth/strava/callback"
    follow_redirect! # /auth/failure?message=access_denied&strategy=strava
    assert_redirected_to connect_path
    assert_equal "Bap needs a Strava connection to work.", flash[:alert]
    assert_not @user.connected?
  end

  test "other Strava failures return to the connect page" do
    sign_in_as @user
    get "/auth/failure", params: { message: "invalid_credentials", strategy: "strava" }
    assert_redirected_to connect_path
    assert_equal "Strava connection didn't complete. Try again.", flash[:alert]
  end

  test "a callback that isn't Strava's is refused" do
    sign_in_as @user
    OmniAuth.config.mock_auth[:strava] = nil # test mode then hands over its "default" provider
    get "/auth/strava/callback"
    assert_redirected_to connect_path
    assert_equal "Strava connection didn't complete. Try again.", flash[:alert]
    assert_not @user.connected?
  end

  test "starting the Strava connection with GET is not allowed" do
    get "/auth/strava"
    assert_response :not_found
  end

  test "real request phase sends the browser to Strava asking for private activities" do
    sign_in_as @user
    OmniAuth.config.test_mode = false
    post "/auth/strava"
    assert_match %r{\Ahttps://www\.strava\.com/oauth/authorize\?}, response.location
    assert_includes response.location, "scope=#{CGI.escape("read,activity:read_all")}"
    assert_includes response.location, "approval_prompt=force"
    assert_includes response.location, "redirect_uri=#{CGI.escape("http://www.example.com/auth/strava/callback")}"
  ensure
    OmniAuth.config.test_mode = true
  end

  test "nobody is asked to connect while Strava isn't configured" do
    original = Rails.configuration.x.strava_enabled
    Rails.configuration.x.strava_enabled = false
    sign_in_as @user
    get dashboard_path
    assert_response :success
    get connect_path
    assert_redirected_to dashboard_path
  ensure
    Rails.configuration.x.strava_enabled = original
  end

  # Minitest 6 has no Object#stub, so swap the method for the block's duration.
  def with_strava_revoke(result)
    revoked = []
    StravaApi.singleton_class.alias_method(:original_revoke, :revoke)
    StravaApi.define_singleton_method(:revoke) { |token| revoked << token; result }
    yield revoked
  ensure
    StravaApi.singleton_class.alias_method(:revoke, :original_revoke)
    StravaApi.singleton_class.remove_method(:original_revoke)
  end

  test "the dashboard has a Disconnect Strava button next to Sign out" do
    sign_in_as users(:one)
    get dashboard_path
    assert_select "form[action=?] input[name=_method][value=delete]", connection_path("strava")
    assert_select "form[action=?][data-turbo-confirm] button", connection_path("strava"), text: "Disconnect Strava"
  end

  test "disconnecting revokes the token on Strava and sends the user back to connect" do
    sign_in_as users(:one)
    with_strava_revoke(true) do |revoked|
      assert_difference("Connection.count", -1) { delete connection_path("strava") }
      assert_equal [ "refresh-one" ], revoked
    end
    assert_redirected_to connect_path
    assert_equal "Disconnected from Strava.", flash[:notice]
    get dashboard_path
    assert_redirected_to connect_path
  end

  test "disconnecting still forgets the connection when Strava doesn't confirm" do
    sign_in_as users(:one)
    with_strava_revoke(false) do
      assert_difference("Connection.count", -1) { delete connection_path("strava") }
    end
    assert_redirected_to connect_path
    assert_equal "Disconnected from Strava.", flash[:notice]
  end

  test "disconnecting without a connection is not found" do
    sign_in_as @user
    with_strava_revoke(true) do |revoked|
      delete connection_path("strava")
      assert_response :not_found
      assert_empty revoked
    end
  end

  test "only known services can be disconnected" do
    sign_in_as users(:one)
    delete "/connections/garmin"
    assert_response :not_found
  end
end
