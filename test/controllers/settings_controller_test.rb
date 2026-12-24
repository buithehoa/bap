require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  test "signed out visitors are sent home to sign in" do
    get "/settings"
    assert_redirected_to root_path
  end

  test "users without a connection are sent to connect" do
    sign_in_as users(:not_connected)
    get "/settings"
    assert_redirected_to connect_path
  end

  test "lists Disconnect Strava, then Log Out" do
    sign_in_as users(:one)
    get "/settings"
    assert_response :success
    assert_equal [ "Disconnect Strava", "Log Out" ], css_select(".setting-title").map { |title| title.text.strip }
  end

  test "Disconnect Strava asks first, then deletes the connection" do
    sign_in_as users(:one)
    get "/settings"
    assert_select "form[action=?][data-turbo-confirm*='Disconnect Strava?']", connection_path("strava") do
      assert_select "input[name=_method][value=delete]"
      assert_select "button .setting-title", "Disconnect Strava"
    end
  end

  test "Log Out submits to the session" do
    sign_in_as users(:one)
    get "/settings"
    assert_select "form[action=?]", session_path do
      assert_select "input[name=_method][value=delete]"
      assert_select "button .setting-title", "Log Out"
    end
  end

  test "only Log Out is offered when Strava isn't set up on the server" do
    original = Rails.configuration.x.strava_enabled
    Rails.configuration.x.strava_enabled = false
    sign_in_as users(:not_connected)
    get "/settings"
    assert_equal [ "Log Out" ], css_select(".setting-title").map { |title| title.text.strip }
  ensure
    Rails.configuration.x.strava_enabled = original
  end

  test "Log Out says which account is signed in" do
    sign_in_as users(:one)
    get "/settings"
    assert_select "form[action=?] .setting-description", session_path, text: "Signed in as one@example.com"
  end

  test "Log Out says how a user without an email signed in" do
    sign_in_as users(:facebook_no_email)
    get "/settings"
    assert_select "form[action=?] .setting-description", session_path, text: "Signed in with Facebook"
  end

  test "every setting has an icon" do
    sign_in_as users(:one)
    get "/settings"
    assert_select ".setting", 2
    assert_select ".setting svg[aria-hidden=true]", 2
  end

  test "links back to the dashboard" do
    sign_in_as users(:one)
    get "/settings"
    assert_select "a[href=?][aria-label='Back to dashboard'] svg", dashboard_path
  end

  test "the icon library's preview page isn't available outside development" do
    get "/rails_icons"
    assert_response :not_found
  end
end
