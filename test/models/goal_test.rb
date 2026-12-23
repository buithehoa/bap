require "test_helper"

class GoalTest < ActiveSupport::TestCase
  def build(user: users(:one), activity: "Run", target: "15", **attrs)
    period = Goal.current_period
    user.goals.new(activity: activity, target: target, starts_on: period.begin, ends_on: period.end, **attrs)
  end

  test "the current period is Monday to Sunday in Ho Chi Minh time" do
    travel_to Time.zone.local(2026, 12, 21, 3, 0) # Monday there, still Sunday in UTC
    assert_equal Date.new(2026, 12, 21)..Date.new(2026, 12, 27), Goal.current_period
    travel_to Time.zone.local(2026, 12, 27, 23, 59)
    assert_equal Date.new(2026, 12, 21)..Date.new(2026, 12, 27), Goal.current_period
  end

  test "accepts decimals with a point or a comma" do
    { "15" => 15, "1.5" => 1.5, " 1,5 " => 1.5 }.each do |input, expected|
      goal = build(target: input)
      assert goal.valid?, input
      assert_equal expected, goal.target
    end
  end

  test "refuses targets that aren't a sensible positive number" do
    [ "", "0", "-3", "0.001", "abc", "15km", "1000.01", "9999999" ].each { |input| assert_not build(target: input).valid?, input }
    assert build(target: "1000").valid?
    assert build(activity: "Yoga", target: "168").valid?
    assert_not build(activity: "Yoga", target: "169").valid?
  end

  test "only supports the listed activities" do
    [ "Hike", "", nil ].each { |activity| assert_not build(activity: activity).valid? }
  end

  test "one goal per activity, user and period" do
    build.save!
    assert_equal [ "Activity already has a goal this week" ], build.tap(&:validate).errors.full_messages
    assert build(activity: "Ride").valid?
    assert build(user: users(:two)).valid?
    assert build(starts_on: Goal.current_period.begin + 7, ends_on: Goal.current_period.end + 7).valid?
  end

  test "ends on or after its start" do
    assert_not build(ends_on: Goal.current_period.begin - 1).valid?
  end

  test "targets in meters or seconds" do
    assert_equal 1_500, build(activity: "Swim", target: "1.5").target_amount
    assert_equal 5_400, build(activity: "Strength", target: "1.5").target_amount
  end

  test "every activity is one of the summary's names" do
    assert_empty Goal::ACTIVITIES - WeeklySummary::GROUPS.keys - WeeklySummary::TIME_TYPES
  end

  test "goals go when the user is deleted, and stay when Strava is disconnected" do
    build.save!
    assert_no_difference("Goal.count") { connections(:one_strava).destroy! }
    assert_difference("Goal.count", -1) { users(:one).reload.destroy! }
  end
end
