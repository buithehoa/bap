require "application_system_test_case"

class SignInTest < ApplicationSystemTestCase
  test "user signs in with Google, sees their email, and signs out" do
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    visit root_path
    click_on "Sign in with Google"
    assert_current_path dashboard_path
    assert_text "one@example.com"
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

  test "the settings icon lines up with the right edge of the page, even with a long name on a phone" do
    users(:one).goals.create!(activity_type: activity_types(:run), target: 10, target_cot: 1,
      starts_on: Goal.current_period.begin, ends_on: Goal.current_period.end)
    [ [ 1200, "User One" ], [ 360, "Wolfeschlegelsteinhausenbergerdorff" * 2 ] ].each do |width, name|
      mock_google_auth(uid: users(:one).uid, name: name, email: users(:one).email_address)
      page.current_window.resize_to(width, 700)
      visit root_path
      click_on "Sign in with Google"
      assert_current_path dashboard_path
      assert_text name
      icon, content, screen = evaluate_script(<<~JS)
        [ document.querySelector("a[aria-label='Settings'] svg").getBoundingClientRect().right,
          document.querySelector("#ranking").getBoundingClientRect().right,
          document.documentElement.clientWidth ]
      JS
      corns = evaluate_script("document.querySelector('#you [role=img]').getBoundingClientRect().right")
      assert_operator corns, :<=, content, "corns at #{width}px"
      assert_in_delta content, icon, 1, "at #{width}px"
      assert_operator icon, :<=, screen
      find("a[aria-label='Settings']").click
      click_on "Log Out"
      assert_button "Sign in with Google"
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "a long list starts near the top of a phone and leaves space below" do
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    page.current_window.resize_to(390, 400) # short, so the page has to scroll
    visit root_path
    click_on "Sign in with Google"
    assert_selector "#you"
    top, below, scrolls = evaluate_script(<<~JS)
      (() => {
        const page = document.documentElement
        return [ document.querySelector("h1").getBoundingClientRect().top + scrollY,
          page.scrollHeight - document.querySelector("#powered-by-strava").getBoundingClientRect().bottom - scrollY,
          page.scrollHeight > page.clientHeight ]
      })()
    JS
    assert scrolls
    assert_operator top, :<=, 40
    assert_operator below, :>=, 48
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "Set Goals stays on one line on a narrow phone" do
    travel_to Time.zone.local(2026, 12, 21, 10, 0) # a Monday, when goals can be set
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    page.current_window.resize_to(360, 700)
    visit root_path
    click_on "Sign in with Google"
    assert_selector "#you a", text: "Set Goals"
    assert_equal 1, evaluate_script("document.querySelector('#you a[href=\"#{goals_path}\"]').getClientRects().length")
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "the Settings and Refresh icons are big enough to tap and line up on the right" do
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    page.current_window.resize_to(390, 700)
    visit root_path
    click_on "Sign in with Google"
    assert_current_path dashboard_path
    { "#ranking" => "a[aria-label='Settings']", "#this-week" => "button[aria-label='Refresh']" }.each do |section, selector|
      find("#you a.name").click if section == "#this-week"
      assert_selector section
      content = evaluate_script("document.querySelector('#{section}').getBoundingClientRect().right")
      width, height, icon_right = evaluate_script(<<~JS)
        (() => {
          const target = document.querySelector("#{selector}")
          const box = target.getBoundingClientRect()
          return [ box.width, box.height, target.querySelector("svg").getBoundingClientRect().right ]
        })()
      JS
      assert_operator [ width, height ].min, :>=, 48, selector
      assert_in_delta content, icon_right, 1, selector
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "the back arrows on Settings and Goals are big enough to tap and line up on the left" do
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    page.current_window.resize_to(390, 700)
    visit root_path
    click_on "Sign in with Google"
    assert_current_path dashboard_path
    { settings_path => "Back to dashboard", goals_path => "Back to your page" }.each do |path, label|
      visit path
      assert_selector "a[aria-label='#{label}']"
      width, height, icon_left, content_left = evaluate_script(<<~JS)
        (() => {
          const link = document.querySelector("a[aria-label='#{label}']")
          const box = link.getBoundingClientRect()
          return [ box.width, box.height, link.querySelector("svg").getBoundingClientRect().left,
                   document.querySelector("main > div").getBoundingClientRect().left ]
        })()
      JS
      assert_operator [ width, height ].min, :>=, 48, path
      assert_in_delta content_left, icon_left, 1, path
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "the refresh icon spins until the new totals arrive" do
    mock_google_auth(uid: users(:one).uid, email: users(:one).email_address)
    visit root_path
    click_on "Sign in with Google"
    assert_current_path dashboard_path
    find("#you a.name").click
    assert_selector "#no-activities"
    assert_equal "none", refresh_icon_animation

    strava_answers = Queue.new
    stub_strava(:activities) { |*, **| strava_answers.pop(timeout: 10); [ strava_activity("Run", distance: 5_000) ] }
    find("button[aria-label='Refresh']").click
    assert_selector "button[aria-label='Refresh']:disabled"
    assert_equal "spin", refresh_icon_animation

    strava_answers << true
    assert_text "5.0 km"
    assert_equal "none", refresh_icon_animation
  ensure
    strava_answers&.push(true)
  end

  private
    def refresh_icon_animation
      evaluate_script("getComputedStyle(document.querySelector(\"button[aria-label='Refresh'] svg\")).animationName")
    end
end
