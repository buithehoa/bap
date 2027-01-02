require "application_system_test_case"

class GoalsTest < ApplicationSystemTestCase
  test "user adds, edits and deletes a goal and sees progress on the dashboard" do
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
    assert_text "COT 5 · Total 12.5 km"

    find("a[aria-label='Back to your page']").click
    assert_text "9.2 / 12.5 km"
    find("a[aria-label='Back to dashboard']").click
    assert_selector "#you", text: "73%"
    find("#you a.name").click

    click_on "Set Goals"
    accept_confirm { find("button[aria-label='Delete Run goal']").click }
    assert_text "No goals yet this week."
  end
end
