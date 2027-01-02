require "test_helper"

class MissedGoalsControllerTest < ActionDispatch::IntegrationTest
  WEEK = Date.new(2026, 12, 21)

  setup do
    travel_to Time.zone.local(2026, 12, 25, 10, 0)
    stub_strava(:activities) { |*, **| flunk "called Strava" }
  end

  test "signed out visitors are sent home to sign in" do
    get missed_goals_path
    assert_redirected_to root_path
  end

  test "shows the week and who missed their goals" do
    add_goal(:one, cot: false)
    add_goal(:facebook_no_email, cot: true, total: true)
    add_goal(:two, cot: false, total: true)
    sign_in_as users(:one)
    get missed_goals_path
    assert_select "h1", "Missed Goals"
    assert_select "#period", "Mon 21 Dec – Sun 27 Dec"
    assert_equal %w[ Participant COT Total ], css_select("thead th").map { |th| th.text.strip }
    assert_equal [ [ "User One", "Missed", "–Not checked" ], [ "Bap member", "Missed", "Reached" ] ], rows
    assert_select "tr.participant .text-green-600 svg", 1
    assert_select "tr.participant .text-red-600 svg", 2
    assert_select "tr.participant[aria-current=true].bg-amber-50", 1
    assert_select "#you th", "User One"
    assert_select "#powered-by-strava"
    assert_no_match "two@example.com", response.body
    assert_no_match "Facebook Person", response.body
    assert_select "#nobody-missed", count: 0
    assert_select "#weeks a", count: 0
  end

  test "goes back and forth between weeks" do
    add_goal(:one, cot: true)
    add_goal(:one, cot: false, total: false, week: WEEK - 7)
    sign_in_as users(:one)
    get missed_goals_path
    assert_select "#weeks a", 1
    assert_select "#weeks a[href=?][aria-label='Previous week'] svg", missed_goals_path(week: "2026-12-14"), 1
    assert_equal "", css_select("#weeks").text.strip # icons only
    get missed_goals_path(week: "2026-12-14")
    assert_select "#period", "Mon 14 Dec – Sun 20 Dec"
    assert_equal [ [ "User One", "Missed", "Missed" ] ], rows
    assert_select "#weeks a", 1
    assert_select "#weeks a[href=?][aria-label='Next week'] svg", missed_goals_path(week: "2026-12-21"), 1
  end

  test "a week in which nobody missed a goal says so" do
    add_goal(:one, cot: true)
    sign_in_as users(:one)
    get missed_goals_path
    assert_select "#period", "Mon 21 Dec – Sun 27 Dec"
    assert_select "#nobody-missed", "No missed goals this week. 🌽"
    assert_select "table", count: 0
  end

  test "an address with a strange week shows the newest" do
    add_goal(:one, cot: true)
    sign_in_as users(:one)
    [ { week: "abc" }, { week: { a: 1 } }, { week: [ "2026-12-14" ] } ].each do |params|
      get missed_goals_path(params)
      assert_select "#period", "Mon 21 Dec – Sun 27 Dec"
    end
  end

  test "before the first check it says so" do
    sign_in_as users(:one)
    get missed_goals_path
    assert_select "#no-results", "No results yet. They appear after the next cutoff."
    assert_select "table", count: 0
  end

  test "the number of queries doesn't grow with the number of members" do
    add_goal(:one, cot: false)
    sign_in_as users(:one)
    get missed_goals_path
    before = count_queries { get missed_goals_path }
    %i[ two facebook_no_email not_connected ].each { |user| add_goal(user, cot: false) }
    assert_equal before, count_queries { get missed_goals_path }
    assert_select "tr.participant", 4
  end

  private
    def add_goal(user, cot: nil, total: nil, week: WEEK)
      users(user).goals.create!(activity_type: activity_types(:run), target_cot: 1, target: 2,
        starts_on: week, ends_on: week + 6, cot_reached: cot, total_reached: total)
    end

    def rows
      css_select("tr.participant").map { |row| row.css("th, td").map { |cell| cell.text.strip } }
    end

    def count_queries(&block)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
      count
    end
end
