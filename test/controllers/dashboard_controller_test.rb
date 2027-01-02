require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  setup { travel_to Time.zone.local(2026, 12, 25, 10, 0) } # past the cutoff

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

  test "lists everyone by progress, highest first, with your row highlighted in its place" do
    progress(:one_strava, 6_400)
    progress(:two_strava, 10_000)
    progress(:facebook_no_email_strava, 8_500)
    sign_in_as users(:one)
    get dashboard_path
    assert_equal [ [ "Bap member", "100%" ], [ "Facebook Person", "85%" ], [ "User One", "64%" ] ], names_and_percents
    assert_select "li.participant:last-child#you.bg-amber-50 [role=img][aria-label='3 of 5 corns']"
    assert_select "li.participant.bg-amber-50", 1
    assert_select "li.participant[aria-current=true]", 1 # tells screen readers which row is yours
    assert_select "#you[aria-current=true]", 1
    assert_select "li.participant > .percent:last-child", 3 # the circle is on the right
    assert_select "#you .grayscale", 2
    assert_select "li.participant a[href=?]", participant_path(users(:two))
    assert_no_match "two@example.com", response.body
    assert_select "#powered-by-strava"
  end

  test "the circle fills with the percentage and becomes a green check only at 100%" do
    { 0 => 0, 2_500 => 25, 9_990 => 99 }.each do |meters, percent|
      show_own_progress(meters)
      assert_select "#you .percent", "#{percent}%"
      assert_select "#you .percent circle[pathLength='100'][stroke-dasharray='#{percent} 100']", 1
      assert_select "#you .percent svg.-rotate-90", 1 # starts at the top
      assert_select "#you .check", 0
    end
    show_own_progress(10_000)
    assert_select "#you .percent .check.bg-green-500 svg", 1
    assert_select "#you .percent .sr-only", "100%"
    assert_select "#you .percent circle", 0
  end

  test "until the cutoff the check means the COT is reached, and those members come first" do
    travel_to Time.zone.local(2026, 12, 24, 23, 59)
    progress(:one_strava, 5_000, cot: 5)
    progress(:two_strava, 7_000, cot: 8)
    progress(:facebook_no_email_strava, 6_000, cot: 5)
    sign_in_as users(:one)
    get dashboard_path
    assert_equal [ [ "Facebook Person", "100%" ], [ "User One", "100%" ], [ "Bap member", "87%" ] ], names_and_percents
    assert_select "#you .check", 1
    assert_select "#you [aria-label='2 of 5 corns']" # the corns still count the whole week

    travel_to Time.zone.local(2026, 12, 25, 0, 0)
    get dashboard_path
    assert_equal [ [ "Bap member", "70%" ], [ "Facebook Person", "60%" ], [ "User One", "50%" ] ], names_and_percents
    assert_select ".check", 0
  end

  test "the dashboard doesn't say when totals were updated" do
    show_own_progress(5_000)
    assert_select "#you .percent", "50%"
    assert_select "#ranking", text: /Updated/, count: 0
  end

  test "members without goals or current totals are listed last, with an empty circle" do
    progress(:one_strava, 0)
    users(:two).goals.create!(activity_type: activity_types(:run), target: 10, target_cot: 1,
      starts_on: Goal.current_period.begin, ends_on: Goal.current_period.end)
    sign_in_as users(:one)
    get dashboard_path
    others = css_select("li.participant:not(#you)").map { |li| [ li.at_css(".percent").text.strip, li.at_css(".status").text.strip ] }
    assert_equal [ [ "–", "Not updated yet" ], [ "–", "No goals this week" ] ], others
    assert_select "li.participant:not(#you) circle", 2 # the grey track only
    assert_select "li.participant:first-child#you .percent", "0%"
  end

  test "without goals your own row links to Set Goals, on Mondays only" do
    sign_in_as users(:one)
    get dashboard_path
    assert_select "#you .status", "No goals this week"
    assert_select "a[href=?]", goals_path, count: 0
    travel_to Time.zone.local(2026, 12, 21, 10, 0)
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

  test "the settings icon and the Missed Goals button are at the top of the dashboard" do
    sign_in_as users(:one)
    get dashboard_path
    assert_select "h1 + div a.bg-red-600[href=?]", missed_goals_path, text: "Missed Goals"
    assert_select "a[href=?][aria-label=Settings] svg", settings_path, 1
  end

  private
    def names_and_percents
      css_select("li.participant").map { |li| [ li.at_css(".name").text.strip, li.at_css(".percent").text.strip ] }
    end

    # Opens the dashboard as user one with this many meters of a 10 km goal.
    def show_own_progress(meters)
      users(:one).goals.delete_all
      WeeklyTotal.delete_all
      progress(:one_strava, meters)
      sign_in_as users(:one)
      get dashboard_path
    end

    # A 10 km Run goal and this many meters run, saved just now.
    def progress(connection, meters, cot: 1)
      connection = connections(connection)
      week = Goal.current_period
      connection.user.goals.create!(activity_type: activity_types(:run), target: 10, target_cot: cot, starts_on: week.begin, ends_on: week.end)
      connection.weekly_totals.create!(week_starts_on: week.begin, fetched_at: Time.current,
        totals: [ { type: "Run", distance_m: meters, moving_time_s: 0 } ])
    end
end
