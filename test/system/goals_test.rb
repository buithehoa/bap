require "application_system_test_case"

class GoalsTest < ApplicationSystemTestCase
  test "user adds, edits and deletes a goal and sees progress on the dashboard" do
    travel_to Time.zone.local(2026, 12, 25, 10, 0) # past the cutoff, so the dashboard shows progress toward the Total
    stub_strava(:activities, [ strava_activity("Run", distance: 9_200) ])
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
    assert_text "9.2 / 12.5 km"
    find("a[aria-label='Back to dashboard']").click
    assert_selector "#you", text: "73%"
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
