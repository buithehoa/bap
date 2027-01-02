require "test_helper"

class GoalsControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 21, 10, 0) # a Monday, when goals can be set
    sign_in_as users(:one)
    @goal = goal_for(users(:one), "Run", 15, target_cot: 5)
  end

  def goal_for(user, activity, target, target_cot: 1)
    user.goals.create!(activity_type: ActivityType.find_by!(name: activity), target: target, target_cot: target_cot, starts_on: "2026-12-21", ends_on: "2026-12-27")
  end

  # Activity, COT and Total of each row.
  def listed_goals
    css_select("tr.goal").map { |row| row.css("th, td").first(3).map { |cell| cell.text.strip } }
  end

  test "requires signing in and a connection" do
    sign_out
    get goals_path
    assert_redirected_to root_path
    sign_in_as users(:not_connected)
    get goals_path
    assert_redirected_to connect_path
  end

  test "lists the week's goals without calling Strava" do
    stub_strava(:activities) { |*, **| flunk "called Strava" }
    goal_for(users(:one), "Swim", 1.5)
    goal_for(users(:two), "Yoga", 2)
    get goals_path
    assert_select "#goal-period", "Mon 21 Dec – Sun 27 Dec"
    assert_equal [ [ "Swim", "1 km", "1.5 km" ], [ "Run", "5 km", "15 km" ] ], listed_goals
    assert_equal [ "Ride (km)", "Strength (hours)", "Yoga (hours)" ], css_select("option").map(&:text)
  end

  test "a new week starts empty and keeps last week's goals" do
    travel_to Time.zone.local(2026, 12, 28, 3, 0) # still Sunday in UTC
    get goals_path
    assert_select "#goal-period", "Mon 28 Dec – Sun 3 Jan"
    assert_select "#no-goals"
    assert Goal.exists?(@goal.id)
  end

  test "adds a goal to the current week, ignoring any user or dates sent" do
    assert_difference("users(:one).goals.count", 1) do
      post goals_path, params: { goal: { activity_type_id: activity_types(:strength).id, target_cot: "1,5", target: "4,5", user_id: users(:two).id, starts_on: "2020-01-01" } }
    end
    assert_redirected_to goals_path
    assert_equal "Strength goal saved.", flash[:notice]
    goal = Goal.find_by!(activity_type: activity_types(:strength))
    assert_equal [ 1.5, 4.5, Date.new(2026, 12, 21), Date.new(2026, 12, 27) ], [ goal.target_cot, goal.target, goal.starts_on, goal.ends_on ]
  end

  test "an invalid goal shows why and keeps what was typed" do
    assert_no_difference("Goal.count") { post goals_path, params: { goal: { activity_type_id: activity_types(:yoga).id, target_cot: "1", target: "abc" } } }
    assert_response :unprocessable_entity
    assert_select "#goal-errors", "Total is not a number."
    assert_select "input[name='goal[target]'][value=abc]"
    assert_select "option[selected]", "Yoga (hours)"
  end

  test "a second goal for the same activity is refused" do
    assert_no_difference("Goal.count") { post goals_path, params: { goal: { activity_type_id: activity_types(:run).id, target_cot: "1", target: "5" } } }
    assert_select "#goal-errors", "Activity already has a goal this week."
  end

  test "edits a goal" do
    get edit_goal_path(@goal)
    assert_select "input[name='goal[target_cot]'][value='5']"
    assert_select "input[name='goal[target]'][value='15']"
    patch goal_path(@goal), params: { goal: { activity_type_id: activity_types(:run).id, target_cot: "6", target: "20" } }
    assert_redirected_to goals_path
    assert_equal [ 6, 20 ], [ @goal.reload.target_cot, @goal.target ]

    patch goal_path(@goal), params: { goal: { activity_type_id: activity_types(:run).id, target_cot: "6", target: "0" } }
    assert_response :unprocessable_entity
    assert_select "#goal-errors", "Total must be greater than 0."
    assert_equal 20, @goal.reload.target
  end

  test "explains the COT and lists both numbers" do
    goal_for(users(:one), "Swim", 1.5).update_column(:target_cot, nil) # saved before COT existed
    get goals_path
    assert_select "#cot", "COT (cutoff time): 24 Dec, 23:59"
    assert_equal [ "COT", "Total" ], css_select("thead th:not(:has(.sr-only))").map { |th| th.text.strip }
    assert_equal [ [ "Swim", "–", "1.5 km" ], [ "Run", "5 km", "15 km" ] ], listed_goals
    assert_select "label", text: "COT"
    assert_select "label", text: "Total"
  end

  test "a COT above the total shows why and keeps both values" do
    assert_no_difference("Goal.count") do
      post goals_path, params: { goal: { activity_type_id: activity_types(:yoga).id, target_cot: "5", target: "2" } }
    end
    assert_response :unprocessable_entity
    assert_select "#goal-errors", "COT can't be more than Total."
    assert_select "input[name='goal[target_cot]'][value='5']"
    assert_select "input[name='goal[target]'][value='2']"
  end

  test "editing a goal saved before COT existed asks for one" do
    @goal.update_column(:target_cot, nil)
    get edit_goal_path(@goal)
    assert_select "input[name='goal[target_cot]'][required]:not([value])"
    patch goal_path(@goal), params: { goal: { activity_type_id: activity_types(:run).id, target_cot: "5", target: "20" } }
    assert_equal [ 5, 20 ], [ @goal.reload.target_cot, @goal.target ]
  end

  test "a COT of 0 can be saved, and shows in the list and when editing" do
    patch goal_path(@goal), params: { goal: { activity_type_id: activity_types(:run).id, target_cot: "0", target: "15" } }
    assert_redirected_to goals_path
    follow_redirect!
    assert_equal [ [ "Run", "0 km", "15 km" ] ], listed_goals
    get edit_goal_path(@goal)
    assert_select "input[name='goal[target_cot]'][value='0']"
  end

  test "deletes a goal" do
    assert_difference("Goal.count", -1) { delete goal_path(@goal) }
    assert_redirected_to goals_path
  end

  test "someone else's goal is not found" do
    other = goal_for(users(:two), "Run", 5)
    get edit_goal_path(other)
    assert_response :not_found
    patch goal_path(other), params: { goal: { target: "1" } }
    assert_response :not_found
    delete goal_path(other)
    assert_response :not_found
    assert_equal 5, other.reload.target
  end

  test "with a goal for every activity there is nothing left to add" do
    (ActivityType.pluck(:name) - [ "Run" ]).each { |activity| goal_for(users(:one), activity, 2) }
    get goals_path
    assert_select "#add-goal form", count: 0
  end

  test "on other days goals are shown but can't be added, edited or deleted" do
    get goals_path
    assert_select "#closed", count: 0
    assert_select "a[aria-label='Edit Run goal']", 1
    assert_select "button[aria-label='Delete Run goal']", 1

    travel_to Time.zone.local(2026, 12, 22, 0, 0)
    get goals_path
    assert_select "#closed", "Goals can be set only on Mondays."
    assert_equal [ [ "Run", "5 km", "15 km" ] ], listed_goals
    assert_select "#add-goal, tr.goal a, tr.goal button", count: 0
    assert_refused { post goals_path, params: { goal: { activity_type_id: activity_types(:yoga).id, target_cot: "1", target: "2" } } }
    assert_refused { get edit_goal_path(@goal) }
    assert_refused { patch goal_path(@goal), params: { goal: { activity_type_id: activity_types(:run).id, target_cot: "1", target: "2" } } }
    assert_refused { delete goal_path(@goal) }
    follow_redirect!
    assert_select "main", text: /Goals can be set only on Mondays\..*Goals can be set only on Mondays\./m, count: 0 # said once
    assert_select "main", text: /Goals can be set only on Mondays\./

    @goal.destroy!
    get goals_path
    assert_select "#no-goals", "No goals this week."
  end

  test "on a Monday last week's goals can't be changed" do
    travel_to Time.zone.local(2026, 12, 28, 10, 0)
    assert_refused { get edit_goal_path(@goal) }
    assert_refused { patch goal_path(@goal), params: { goal: { activity_type_id: activity_types(:run).id, target_cot: "1", target: "2" } } }
    assert_refused { delete goal_path(@goal) }
  end

  def assert_refused(&request)
    assert_no_difference("Goal.count", &request)
    assert_redirected_to goals_path
    assert_equal "Goals can be set only on Mondays.", flash[:alert]
    assert_equal [ 5, 15 ], [ @goal.reload.target_cot, @goal.target ]
  end

  test "links back to your own page once, at the top" do
    get goals_path
    assert_select "a[href=?]", participant_path(users(:one)), 1
    assert_select "a[href=?][aria-label='Back to your page'] + h1", participant_path(users(:one)), text: "Goals"
  end
end
