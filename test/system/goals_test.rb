require "application_system_test_case"

class GoalsTest < ApplicationSystemTestCase
  test "user adds, edits and deletes a goal and sees progress on the dashboard" do
    travel_to Time.zone.local(2026, 12, 21, 10, 0) # a Monday, when goals can be set
    stub_strava(:activities, [ strava_activity("Run", distance: 4_600) ])
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    visit root_path
    click_on "Sign in with Google"
    find("#you a.name").click
    click_on "Set Goals"

    select "Run (km)", from: "Activity"
    fill_in "COT", with: "5"
    fill_in "Total", with: "15"
    click_on "Add"
    assert_text "Run goal saved."

    find("a[aria-label='Edit Run goal']").click
    assert_selector "h1", text: "Edit goal" # both pages have a Total field
    fill_in "Total", with: "12,5"
    click_on "Save"
    assert_selector "tr.goal", text: "Run 5 km 12.5 km"

    find("a[aria-label='Back to your page']").click
    assert_text "4.6 / 12.5 km"
    find("a[aria-label='Back to dashboard']").click
    assert_selector "#you", text: "92%" # of the COT
    find("#you a.name").click

    click_on "Set Goals"
    accept_confirm { find("button[aria-label='Delete Run goal']").click }
    assert_text "No goals yet this week."
  end

  test "the goals table fits a narrow phone with the amounts on one line" do
    week = Goal.current_period
    { strength: [ 1.5, 4 ], ride: [ 25, 100 ] }.each do |type, (cot, total)|
      users(:one).goals.create!(activity_type: activity_types(type), target_cot: cot, target: total, starts_on: week.begin, ends_on: week.end)
    end
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    page.current_window.resize_to(360, 1400) # tall, so no scrollbar takes width a phone wouldn't lose
    visit root_path
    click_on "Sign in with Google"
    assert_selector "#you"
    visit goals_path
    assert_selector "tr.goal", count: 2
    heights, table, page_width, screen = evaluate_script(<<~JS)
      [ [...document.querySelectorAll("tr.goal")].map(row => row.getBoundingClientRect().height),
        [ document.querySelector("table").getBoundingClientRect().right, document.querySelector("#goals").getBoundingClientRect().right ],
        document.documentElement.scrollWidth, document.documentElement.clientWidth ]
    JS
    assert_operator heights.max, :<, 60 # two lines would be taller
    assert_operator table.first, :<=, table.last
    assert_equal [ 360, 360 ], [ page_width, screen ]
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "Missed Goals opens from the dashboard of a narrow phone and goes from week to week" do
    travel_to Time.zone.local(2026, 12, 25, 10, 0)
    [ [ "2026-12-14", false ], [ "2026-12-21", true ] ].each do |week, reached|
      users(:one).goals.create!(activity_type: activity_types(:run), target_cot: 5, target: 20, starts_on: week, ends_on: week.to_date + 6, cot_reached: reached)
    end
    mock_google_auth(uid: users(:one).uid, name: "Wolfeschlegelsteinhausenbergerdorff" * 2, email: users(:one).email_address)
    page.current_window.resize_to(360, 1400) # tall, so no scrollbar takes width a phone wouldn't lose
    visit root_path
    click_on "Sign in with Google"
    assert_selector "a", text: "Missed Goals"
    button = evaluate_script("(() => { const box = document.querySelector(\"a[href='/missed_goals']\").getBoundingClientRect(); return [ box.height, document.querySelector('h1').getBoundingClientRect().right <= box.left ] })()")
    assert_operator button.first, :<, 50 # one line
    assert button.last
    assert_equal 360, evaluate_script("document.documentElement.scrollWidth")
    page.current_window.resize_to(320, 1400)
    assert_equal 320, evaluate_script("document.documentElement.scrollWidth")
    page.current_window.resize_to(360, 1400)

    click_on "Missed Goals"
    assert_selector "h1", text: "Missed Goals" # the dashboard shows the same dates
    assert_text "Mon 21 Dec – Sun 27 Dec"
    assert_equal 360, evaluate_script("document.documentElement.scrollWidth")
    sizes = evaluate_script("[...document.querySelectorAll('#weeks a')].map(link => { const box = link.getBoundingClientRect(); return Math.min(box.width, box.height) })")
    assert_operator sizes.min, :>=, 44 # big enough to tap
    left = ->(label) { evaluate_script("document.querySelector(\"a[aria-label='#{label}']\").getBoundingClientRect().left") }
    assert_operator left.("Previous week"), :<, 180 # on the left, also without a next week
    click_on "Previous week"
    assert_text "Mon 14 Dec – Sun 20 Dec"
    assert_operator left.("Next week"), :>, 180
    click_on "Next week"
    assert_text "Mon 21 Dec – Sun 27 Dec"
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "a small COT still shows as its own bar on a phone" do
    week = Goal.current_period
    users(:one).goals.create!(activity_type: activity_types(:run), target_cot: 1, target: 100, starts_on: week.begin, ends_on: week.end)
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    page.current_window.resize_to(360, 700)
    visit root_path
    click_on "Sign in with Google"
    find("#you a.name").click
    assert_selector "progress", count: 2
    cot, rest, line = evaluate_script(<<~JS)
      (() => {
        const box = selector => document.querySelector(selector).getBoundingClientRect()
        const cot = box("progress[aria-label='Run COT']"), rest = box("progress[aria-label='Run rest of week']")
        return [ cot.width, { left: rest.left - cot.right, right: rest.right }, box("li.activity-total").right ]
      })()
    JS
    assert_operator cot, :>=, 12
    assert_operator rest["left"], :>, 0 # the gap that marks the COT
    assert_operator rest["right"], :<, line
  ensure
    page.current_window.resize_to(1400, 1400)
  end
end
