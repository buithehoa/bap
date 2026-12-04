require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  test "signed out visitors are sent home to sign in" do
    get dashboard_path
    assert_redirected_to root_path
    assert_equal "Sign in to continue.", flash[:alert]
  end

  test "shows the google user's photo, name and email" do
    sign_in_as users(:one)
    get dashboard_path
    assert_response :success
    assert_select "img#avatar[src=?]", users(:one).image_url
    assert_select "#account-name", "User One"
    assert_select "#account-email", "Signed in as one@example.com"
    assert_select "form[action=?] input[name=_method][value=delete]", session_path
    assert_select "form[action=?] button", session_path, text: "Sign out"
  end

  test "shows the provider when a facebook user has no email" do
    sign_in_as users(:facebook_no_email)
    get dashboard_path
    assert_select "#account-email", "Signed in with Facebook"
  end

  test "renders without a photo or name for users who have none" do
    sign_in_as users(:two)
    get dashboard_path
    assert_select "img#avatar", count: 0
    assert_select "#account-name", count: 0
    assert_select "#account-email", "Signed in as two@example.com"
  end

  test "shows this week's totals per activity group" do
    stub_strava(:activities, [ strava_activity("Run", distance: 10_050, moving_time: 3_000),
                               strava_activity("TrailRun", distance: 2_300, moving_time: 900),
                               strava_activity("WeightTraining", moving_time: 5_400) ])
    sign_in_as users(:one)
    get dashboard_path
    assert_select "#this-week h2", "This week"
    assert_select "#this-week li.activity-total", 2
    assert_select "#this-week li.activity-total", text: /Run\s*12.4 km/
    assert_select "#this-week li.activity-total", text: /Weight Training\s*1h 30m/
    assert_select "form[action=?] button", refresh_dashboard_path, text: "Refresh"
  end

  test "an empty week says so" do
    sign_in_as users(:one)
    get dashboard_path
    assert_select "#no-activities", "No activities yet this week. 🌽"
  end

  test "Strava being down shows a message instead of an error page" do
    stub_strava(:activities) { |*, **| raise StravaApi::Error, "502" }
    sign_in_as users(:one)
    get dashboard_path
    assert_response :success
    assert_select "#strava-unavailable", "Couldn't reach Strava. Try again in a few minutes."
  end

  test "a revoked Strava connection is removed and the user is sent to connect again" do
    stub_strava(:activities) { |*, **| raise StravaApi::Unauthorized }
    sign_in_as users(:one)
    assert_difference("Connection.count", -1) { get dashboard_path }
    assert_redirected_to connect_path
    assert_equal "Strava access was removed. Connect Strava again.", flash[:alert]
  end

  test "refresh drops the cached week" do
    sign_in_as users(:one)
    expired = []
    WeeklySummary.alias_method(:original_expire, :expire)
    WeeklySummary.define_method(:expire) { expired << connection.id }
    post refresh_dashboard_path
    assert_redirected_to dashboard_path
    assert_equal [ connections(:one_strava).id ], expired
  ensure
    WeeklySummary.alias_method(:expire, :original_expire)
    WeeklySummary.remove_method(:original_expire)
  end
end
