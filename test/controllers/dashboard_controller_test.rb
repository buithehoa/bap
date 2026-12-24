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
    assert_select "#this-week li.activity-total", text: /Strength\s*1h 30m/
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

  test "shows progress for goals, including ones not started" do
    { "Run" => 15, "Swim" => 3, "Strength" => 1.5 }.each { |activity, target| add_goal(activity, target) }
    stub_strava(:activities, [ strava_activity("Run", distance: 9_200), strava_activity("Ride", distance: 20_000),
                               strava_activity("WeightTraining", moving_time: 7_200) ])
    sign_in_as users(:one)
    get dashboard_path
    lines = css_select("#this-week li.activity-total").map { |li| li.text.squish }
    assert_equal [ "Swim 0 / 3 km", "Ride 20.0 km", "Run 9.2 / 15 km", "Strength 🌽 2h 00m / 1.5 h" ], lines
    assert_select "progress", 3
    assert_select "progress[aria-label='Run goal'][value='9200'][max='15000']"
    assert_select "progress[aria-label='Strength goal'][value='5400'][max='5400']"
  end

  test "a goal's bar is yellow until the target is met, then green" do
    add_goal("Swim", 3)
    { 2_999 => "amber", 3_000 => "green", 3_001 => "green" }.each do |meters, color|
      stub_strava(:activities, [ strava_activity("Swim", distance: meters) ])
      sign_in_as users(:one)
      get dashboard_path
      bar_colors = css_select("progress[aria-label='Swim goal']").sole["class"].scan(/bar\]:bg-(amber|green)|value\]:bg-(amber|green)/).flatten.compact.uniq
      assert_equal [ color ], bar_colors, "#{meters} m of 3 km"
    end
  end

  test "goals show on a week without activities, but not other weeks' or other people's" do
    add_goal("Yoga", 2)
    add_goal("Run", 10, period: Goal.current_period.begin.prev_week.all_week)
    add_goal("Swim", 3, user: users(:two))
    sign_in_as users(:one)
    get dashboard_path
    assert_select "#no-activities", count: 0
    assert_equal [ "Yoga 0m / 2 h" ], css_select("li.activity-total").map { |li| li.text.squish }
  end

  test "renaming or regrouping an activity type keeps goals and totals together" do
    add_goal("Strength", 4)
    activity_types(:strength).update!(name: "Gym")
    ProviderActivityType.create!(activity_type: activity_types(:strength), provider: "strava", provider_type: "Crossfit")
    stub_strava(:activities, [ strava_activity("WeightTraining", moving_time: 3_600), strava_activity("Crossfit", moving_time: 1_800) ])
    sign_in_as users(:one)
    get dashboard_path
    assert_equal [ "Gym 1h 30m / 4 h" ], css_select("li.activity-total").map { |li| li.text.squish }
  end

  test "Set Goals is the only button; disconnecting and logging out live in settings" do
    sign_in_as users(:one)
    get dashboard_path
    assert_select "a[href=?]", goals_path, text: "Set Goals"
    assert_select "form[action=?]", connection_path("strava"), count: 0
    assert_select "form[action=?]", session_path, count: 0
  end

  test "a settings icon sits next to the user's name" do
    sign_in_as users(:one)
    get dashboard_path
    assert_select "#account-name + a[href='/settings'][aria-label=Settings] svg", 1
    assert_select "a[href='/settings']", 1
  end

  test "without a name, the settings icon sits next to the sign-in line" do
    sign_in_as users(:two)
    get dashboard_path
    assert_select "#account-email + a[href='/settings'][aria-label=Settings] svg", 1
    assert_select "a[href='/settings']", 1
  end

  def add_goal(activity, target, user: users(:one), period: Goal.current_period)
    user.goals.create!(activity_type: ActivityType.find_by!(name: activity), target: target, starts_on: period.begin, ends_on: period.end)
  end
end
