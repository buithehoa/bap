require "application_system_test_case"

class SignInTest < ApplicationSystemTestCase
  test "user signs in with Google, sees their email, and signs out" do
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    visit root_path
    click_on "Sign in with Google"
    assert_current_path dashboard_path
    assert_text "Signed in as one@example.com"
    find("a[aria-label='Settings']").click
    click_on "Log Out"
    assert_current_path root_path
    assert_button "Sign in with Google"
  end

  test "a new Facebook user without an email connects Strava, then sees the dashboard" do
    mock_facebook_auth(uid: "fb-sys", name: "Sys FB")
    mock_strava_auth(uid: "3001")
    visit root_path
    click_on "Continue with Facebook"
    assert_current_path connect_path
    assert_selector "button#garmin-coming-soon[disabled]", text: "Garmin Connect™"
    find("button img[alt='Connect with Strava']").click
    assert_current_path dashboard_path
    assert_text "Sys FB"
    assert_text "Signed in with Facebook"
    assert_selector "img[alt='Powered by Strava']"
  end

  test "user disconnects Strava from settings, after confirming" do
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    visit root_path
    click_on "Sign in with Google"
    find("a[aria-label='Settings']").click
    dismiss_confirm { click_on "Disconnect Strava" }
    assert_current_path "/settings"
    accept_confirm { click_on "Disconnect Strava" }
    assert_text "Disconnected from Strava."
    assert_current_path connect_path
  end

  test "the settings icon stays on a phone's screen with a long name and email" do
    mock_google_auth(uid: users(:one).uid, name: "Wolfeschlegelsteinhausenbergerdorff" * 2, email: "#{"long" * 15}@example.com")
    visit root_path
    page.current_window.resize_to(360, 700)
    click_on "Sign in with Google"
    assert_selector "a[aria-label='Settings']"
    right_edge, screen_width = evaluate_script("[document.querySelector(\"a[aria-label='Settings']\").getBoundingClientRect().right, document.documentElement.clientWidth]")
    assert_operator right_edge, :<=, screen_width
  ensure
    page.current_window.resize_to(1400, 1400)
  end
end
