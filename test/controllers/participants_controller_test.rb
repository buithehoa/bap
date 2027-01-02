require "test_helper"

class ParticipantsControllerTest < ActionDispatch::IntegrationTest
  test "a distance goal looks finished only once it is" do
    add_goal("Run", 10)
    { 9_990 => "Run 9.9 / 10 km", 10_000 => "Run 🌽 10 / 10 km", 10_060 => "Run 🌽 10.1 / 10 km" }.each do |meters, line|
      WeeklyTotal.delete_all
      stub_strava(:activities, [ strava_activity("Run", distance: meters) ])
      sign_in_as users(:one)
      get participant_path(users(:one))
      assert_equal line, css_select("li.activity-total").sole.text.squish
    end
  end

  test "a member whose sign-in sends no name is never shown by their email" do
    mock_google_auth(uid: users(:two).uid, email: "two@example.com")
    get "/auth/google_oauth2/callback"
    assert_nil users(:two).reload.name

    [ nil, "Two@Example.com" ].each do |saved_name| # sign-in used to save the email as the name
      users(:two).update!(name: saved_name)
      sign_in_as users(:one)
      [ dashboard_path, participant_path(users(:two)) ].each do |path|
        get path
        assert_response :success
        assert_no_match(/two@example.com/i, response.body)
        assert_select "main", text: /Bap member/
      end
    end
  end

  test "shows this week's totals per activity group" do
    stub_strava(:activities, [ strava_activity("Run", distance: 10_050, moving_time: 3_000),
                               strava_activity("TrailRun", distance: 2_300, moving_time: 900),
                               strava_activity("WeightTraining", moving_time: 5_400) ])
    sign_in_as users(:one)
    get participant_path(users(:one))
    assert_select "#this-week h2", "This week"
    assert_select "#this-week li.activity-total", 2
    assert_select "#this-week li.activity-total", text: /Run\s*12.4 km/
    assert_select "#this-week li.activity-total", text: /Strength\s*1h 30m/
    assert_select "form[action=?] button[aria-label=Refresh] svg", refresh_participants_path
  end

  test "an empty week says so" do
    sign_in_as users(:one)
    get participant_path(users(:one))
    assert_select "#no-activities", "No activities yet this week. 🌽"
  end

  test "a revoked Strava connection is removed and the user is sent to connect again" do
    stub_strava(:activities) { |*, **| raise StravaApi::Unauthorized }
    sign_in_as users(:one)
    assert_difference("Connection.count", -1) { get participant_path(users(:one)) }
    assert_redirected_to connect_path
    assert_equal "Strava access was removed. Connect Strava again.", flash[:alert]
  end

  test "shows progress for goals, including ones not started" do
    { "Run" => 15, "Swim" => 3, "Strength" => 1.5 }.each { |activity, target| add_goal(activity, target) }
    stub_strava(:activities, [ strava_activity("Run", distance: 9_200), strava_activity("Ride", distance: 20_000),
                               strava_activity("WeightTraining", moving_time: 7_200) ])
    sign_in_as users(:one)
    get participant_path(users(:one))
    lines = css_select("#this-week li.activity-total").map { |li| li.text.squish }
    assert_equal [ "Swim 0 / 3 km", "Ride 20.0 km", "Run 9.2 / 15 km", "Strength 🌽 2h 00m / 1.5 h" ], lines
    assert_select "progress", 3
    assert_select "progress[aria-label='Run goal'][value='9200'][max='15000']"
    assert_select "progress[aria-label='Strength goal'][value='5400'][max='5400']"
  end

  test "a goal's bar is yellow until the target is met, then green" do
    add_goal("Swim", 3)
    { 2_999 => "amber", 3_000 => "green", 3_001 => "green" }.each do |meters, color|
      WeeklyTotal.delete_all
      stub_strava(:activities, [ strava_activity("Swim", distance: meters) ])
      sign_in_as users(:one)
      get participant_path(users(:one))
      bar_colors = css_select("progress[aria-label='Swim goal']").sole["class"].scan(/bar\]:bg-(amber|green)|value\]:bg-(amber|green)/).flatten.compact.uniq
      assert_equal [ color ], bar_colors, "#{meters} m of 3 km"
    end
  end

  test "goals show on a week without activities, but not other weeks' or other people's" do
    add_goal("Yoga", 2)
    add_goal("Run", 10, period: Goal.current_period.begin.prev_week.all_week)
    add_goal("Swim", 3, user: users(:two))
    sign_in_as users(:one)
    get participant_path(users(:one))
    assert_select "#no-activities", count: 0
    assert_equal [ "Yoga 0m / 2 h" ], css_select("li.activity-total").map { |li| li.text.squish }
  end

  test "renaming or regrouping an activity type keeps goals and totals together" do
    add_goal("Strength", 4)
    activity_types(:strength).update!(name: "Gym")
    ProviderActivityType.create!(activity_type: activity_types(:strength), provider: "strava", provider_type: "Crossfit")
    stub_strava(:activities, [ strava_activity("WeightTraining", moving_time: 3_600), strava_activity("Crossfit", moving_time: 1_800) ])
    sign_in_as users(:one)
    get participant_path(users(:one))
    assert_equal [ "Gym 1h 30m / 4 h" ], css_select("li.activity-total").map { |li| li.text.squish }
  end

  test "another member's page shows their week, without email, Refresh or Set Goals, and without calling Strava" do
    add_goal("Run", 10, user: users(:two))
    connections(:two_strava).weekly_totals.create!(week_starts_on: Goal.current_period.begin, fetched_at: 3.hours.ago,
      totals: [ { type: "Run", distance_m: 5_000, moving_time_s: 1_500 } ])
    stub_strava(:activities) { |*, **| raise "called Strava" }
    sign_in_as users(:one)
    get participant_path(users(:two))
    assert_response :success
    assert_select "h1", "Bap member"
    assert_select "li.activity-total", text: %r{Run\s*5 / 10 km}
    assert_select "#updated-at", "Updated about 3 hours ago"
    assert_no_match "two@example.com", response.body
    assert_select "form[action=?]", refresh_participants_path, count: 0
    assert_select "main a[href=?]", goals_path, count: 0
    assert_select "#powered-by-strava"
  end

  test "another member without current totals says so" do
    sign_in_as users(:one)
    get participant_path(users(:two))
    assert_select "#not-updated", "Not updated yet."
  end

  test "your own page has Refresh, and Set Goals on Mondays only" do
    sign_in_as users(:one)
    { 21 => 1, 22 => 0 }.each do |day, links|
      travel_to Time.zone.local(2026, 12, day, 10, 0)
      get participant_path(users(:one))
      assert_select "form[action=?] button[aria-label=Refresh] svg", refresh_participants_path
      assert_select "a[href=?]", goals_path, text: "Set Goals", count: links
    end
  end

  test "when Strava is down your saved totals still show, with a message" do
    connections(:one_strava).weekly_totals.create!(week_starts_on: Goal.current_period.begin, fetched_at: 1.hour.ago,
      totals: [ { type: "Run", distance_m: 5_000, moving_time_s: 1_500 } ])
    stub_strava(:activities) { |*, **| raise StravaApi::Error, "502" }
    sign_in_as users(:one)
    get participant_path(users(:one))
    assert_select "#strava-unavailable", "Couldn't reach Strava. Try again in a few minutes."
    assert_select "li.activity-total", text: /Run\s*5.0 km/
  end

  test "refresh asks Strava even when the totals are fresh" do
    WeeklyTotal.refresh!(connections(:one_strava))
    stub_strava(:activities, [ strava_activity("Run", distance: 5_000) ])
    sign_in_as users(:one)
    post refresh_participants_path
    assert_redirected_to participant_path(users(:one))
    follow_redirect!
    assert_select "li.activity-total", text: /Run\s*5.0 km/
  end

  test "a refresh that can't reach Strava says so" do
    stub_strava(:activities) { |*, **| raise StravaApi::Error, "502" }
    sign_in_as users(:one)
    post refresh_participants_path
    assert_redirected_to participant_path(users(:one))
    assert_equal "Couldn't reach Strava. Try again in a few minutes.", flash[:alert]
  end

  test "unknown and unconnected members are a 404, and visitors must sign in" do
    get participant_path(users(:one))
    assert_redirected_to root_path
    sign_in_as users(:one)
    [ users(:not_connected).id, 0 ].each do |id|
      get participant_path(id)
      assert_response :not_found
    end
  end

  test "each bar is yellow until full, then green" do
    { 3_000 => %w[ amber amber ], 5_000 => %w[ green amber ], 19_990 => %w[ green amber ], 20_000 => %w[ green green ] }.each do |meters, colors|
      assert_equal colors, bar_colors_for(meters, cot: 5, total: 20), "#{meters} m"
    end
  end

  test "the COT line shows until the cutoff and then goes, without saying it was missed" do
    travel_to Time.zone.local(2027, 1, 7, 23, 59)
    show_run(4_990, cot: 5, total: 20)
    assert_select ".cot", "COT: 4.9 / 5 km"
    show_run(5_000, cot: 5, total: 20)
    assert_select ".cot", "COT: 5 km ✓"
    show_run(12_360, cot: 5.05, total: 20) # no second distance that could round differently from the main line
    assert_select "li.activity-total", text: %r{12.3 / 20 km}
    assert_select ".cot", "COT: 5.05 km ✓"
    travel_to Time.zone.local(2027, 1, 8, 0, 0)
    show_run(4_990, cot: 5, total: 20)
    assert_select ".cot", count: 0
    assert_select "progress", 2
    assert_select "main", text: /missed/i, count: 0
  end

  test "a COT of 0 shows one bar toward the Total, and a reached COT on the dashboard" do
    travel_to Time.zone.local(2027, 1, 7, 23, 59)
    show_run(5_000, cot: 0, total: 20)
    assert_select "progress", 1
    assert_select "progress[aria-label='Run goal'][value='5000'][max='20000']", 1
    assert_select ".cot", count: 0
    get dashboard_path
    assert_select "#you .bg-green-500 svg", 1
    travel_to Time.zone.local(2027, 1, 8, 0, 0)
    get dashboard_path
    assert_select "#you .percent", "25%"
  end

  test "a goal saved before COT existed looks the same as before" do
    show_run(8_000, cot: nil, total: 20)
    assert_select "progress[aria-label='Run goal'][value='8000'][max='20000']", 1
    assert_select ".cot", count: 0
    get dashboard_path
    assert_select "#you .percent", "40%"
  end

  # Gives user one a Run goal and this many meters, saved just now, and opens their page.
  def show_run(meters, cot:, total:)
    users(:one).goals.delete_all
    WeeklyTotal.delete_all
    add_goal("Run", total, cot: cot)
    connections(:one_strava).weekly_totals.create!(week_starts_on: Goal.current_period.begin, fetched_at: Time.current,
      totals: [ { type: "Run", distance_m: meters, moving_time_s: 0 } ])
    sign_in_as users(:one)
    get participant_path(users(:one))
  end

  def bar_colors_for(meters, cot:, total:)
    show_run(meters, cot: cot, total: total)
    css_select("progress").map { |bar| bar["class"].scan(/progress-(?:bar|value)\]:bg-(amber|green)/).flatten.uniq.sole }
  end

  # Without cot:, a goal as saved before COT existed.
  def add_goal(activity, target, cot: nil, user: users(:one), period: Goal.current_period)
    user.goals.new(activity_type: ActivityType.find_by!(name: activity), target: target, target_cot: cot, starts_on: period.begin, ends_on: period.end)
      .save!(validate: !cot.nil?)
  end
end
