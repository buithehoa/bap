require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  test "signed out visitors are sent home to sign in" do
    get dashboard_path
    assert_redirected_to root_path
    assert_equal "Sign in to continue.", flash[:alert]
  end

  test "a revoked Strava connection is removed and the user is sent to connect again" do
    stub_strava(:activities) { |*, **| raise StravaApi::Unauthorized }
    sign_in_as users(:one)
    assert_difference("Connection.count", -1) { get dashboard_path }
    assert_redirected_to connect_path
    assert_equal "Strava access was removed. Connect Strava again.", flash[:alert]
  end

  test "ranks members by progress, with you at the top" do
    progress(:one_strava, 6_400)
    progress(:two_strava, 10_000)
    progress(:facebook_no_email_strava, 8_500)
    sign_in_as users(:one)
    get dashboard_path
    rows = css_select("li.participant").map { |li| [ li.at_css(".rank").text.strip, li.at_css(".name").text.strip, li.at_css(".percent").text.strip ] }
    assert_equal [ [ "3", "User One", "64%" ], [ "1", "Bap member", "100%" ], [ "2", "Facebook Person", "85%" ] ], rows
    assert_select "li.participant:first-child#you [role=img][aria-label='3 of 5 corns']"
    assert_select "#you .grayscale", 2
    assert_select "li.participant a[href=?]", participant_path(users(:two))
    assert_no_match "two@example.com", response.body
    assert_select "#powered-by-strava"
  end

  test "members without goals or current totals are listed last, without a rank" do
    progress(:one_strava, 0)
    users(:two).goals.create!(activity_type: activity_types(:run), target: 10, target_cot: 1,
      starts_on: Goal.current_period.begin, ends_on: Goal.current_period.end)
    sign_in_as users(:one)
    get dashboard_path
    others = css_select("li.participant:not(#you)").map { |li| [ li.at_css(".rank").text.strip, li.at_css(".status").text.strip ] }
    assert_equal [ [ "–", "Not updated yet" ], [ "–", "No goals this week" ] ], others
    assert_select "#you .rank", "1"
  end

  test "without goals your own row links to Set Goals" do
    sign_in_as users(:one)
    get dashboard_path
    assert_select "#you a[href=?]", goals_path, text: "Set Goals"
    assert_select "a[href=?]", goals_path, 1 # the other members have no goals either
  end

  test "opening the dashboard updates only your own totals" do
    tokens = []
    stub_strava(:activities) { |token, **| tokens << token; [] }
    sign_in_as users(:one)
    get dashboard_path
    assert_equal [ "access-one" ], tokens
  end

  test "when Strava is down the ranking still shows, with a message" do
    stub_strava(:activities) { |*, **| raise StravaApi::Error, "502" }
    sign_in_as users(:one)
    get dashboard_path
    assert_response :success
    assert_select "#strava-unavailable"
    assert_select "li.participant", 3
  end

  test "with Strava switched off, someone without a connection sees the others and no row of their own" do
    original = Rails.configuration.x.strava_enabled
    Rails.configuration.x.strava_enabled = false
    sign_in_as users(:not_connected)
    get dashboard_path
    assert_response :success
    assert_select "#you", count: 0
    assert_select "li.participant", 3
  ensure
    Rails.configuration.x.strava_enabled = original
  end

  test "the settings icon stays on the dashboard" do
    sign_in_as users(:one)
    get dashboard_path
    assert_select "a[href=?][aria-label=Settings] svg", settings_path, 1
  end

  private
    # A 10 km Run goal and this many meters run, saved just now.
    def progress(connection, meters)
      connection = connections(connection)
      week = Goal.current_period
      connection.user.goals.create!(activity_type: activity_types(:run), target: 10, target_cot: 1, starts_on: week.begin, ends_on: week.end)
      connection.weekly_totals.create!(week_starts_on: week.begin, fetched_at: Time.current,
        totals: [ { type: "Run", distance_m: meters, moving_time_s: 0 } ])
    end
end
