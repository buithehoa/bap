require "test_helper"

class GoalTest < ActiveSupport::TestCase
  def build(user: users(:one), type: :run, target: "15", target_cot: "1", **attrs)
    period = Goal.current_period
    user.goals.new(activity_type: type && activity_types(type), target: target, target_cot: target_cot, starts_on: period.begin, ends_on: period.end, **attrs)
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
    assert build(type: :yoga, target: "168").valid?
    assert_not build(type: :yoga, target: "169").valid?
  end

  test "COT accepts a comma, and may equal the total" do
    assert_equal 1.5, build(target_cot: " 1,5 ").tap(&:validate!).target_cot
    assert build(target: "15", target_cot: "15").valid?
  end

  test "COT may be 0, when nothing is due by the cutoff; the total then counts all week" do
    travel_to Time.zone.local(2026, 12, 21, 10, 0)
    goal = build(target: "15", target_cot: "0").tap(&:validate!)
    assert_equal [ 0, 15_000 ], [ goal.target_cot, goal.due_amount ]
    assert_equal 1_000, build(target: "15", target_cot: "1").due_amount
  end

  test "refuses a COT that is missing, negative or more than the total" do
    { "" => "COT is not a number", "abc" => "COT is not a number", "-1" => "COT must be greater than or equal to 0",
      "15.01" => "COT can't be more than Total" }.each do |input, message|
      assert_equal [ message ], build(target: "15", target_cot: input).tap(&:validate).errors.full_messages, input
    end
  end

  test "a wrong total is the only complaint when the COT is fine" do
    assert_equal [ "Total is not a number" ], build(target: "abc", target_cot: "5").tap(&:validate).errors.full_messages
  end

  test "the COT is the end of Thursday in Ho Chi Minh time" do
    goal = build(starts_on: "2027-01-04", ends_on: "2027-01-10")
    assert_equal "2027-01-07 23:59 +0700", Goal.cot(goal.period).strftime("%F %H:%M %z")
    travel_to Time.zone.local(2027, 1, 7, 23, 59)
    assert_not goal.cot_passed?
    travel_to Time.zone.local(2027, 1, 8, 0, 0)
    assert goal.cot_passed?
  end

  test "COT in meters or seconds, nil for goals saved before it existed" do
    assert_equal 1_500, build(type: :swim, target: "3", target_cot: "1.5").target_cot_amount
    assert_nil build(target_cot: nil).target_cot_amount
  end

  test "needs an activity type" do
    assert_equal [ "Activity must exist" ], build(type: nil).tap(&:validate).errors.full_messages
  end

  test "one goal per activity, user and period" do
    build.save!
    assert_equal [ "Activity already has a goal this week" ], build.tap(&:validate).errors.full_messages
    assert build(type: :ride).valid?
    assert build(user: users(:two)).valid?
    assert build(starts_on: Goal.current_period.begin + 7, ends_on: Goal.current_period.end + 7).valid?
  end

  test "ends on or after its start" do
    assert_not build(ends_on: Goal.current_period.begin - 1).valid?
  end

  test "targets in meters or seconds" do
    assert_equal 1_500, build(type: :swim, target: "1.5").target_amount
    assert_equal 5_400, build(type: :strength, target: "1.5").target_amount
  end

  test "goals go when the user is deleted, and stay when Strava is disconnected" do
    build.save!
    assert_no_difference("Goal.count") { connections(:one_strava).destroy! }
    assert_difference("Goal.count", -1) { users(:one).reload.destroy! }
  end

  test "goals can be set all Monday, Vietnam time, and only this week's can be changed" do
    monday = Date.new(2026, 12, 21)
    this_week, last_week = [ monday, monday - 7 ].map { |day| Goal.new(starts_on: day, ends_on: day + 6) }
    { [ 20, 23, 59, 59 ] => false, [ 21, 0, 0, 0 ] => true, [ 21, 23, 59, 59 ] => true, [ 22, 0, 0, 0 ] => false }.each do |time, open|
      travel_to Time.zone.local(2026, 12, *time)
      assert_equal [ open, open, false ], [ Goal.setting_open?, this_week.changeable?, last_week.changeable? ], time.inspect
    end
  end

  test "the cutoff is the end of the COT day or of the week, in Vietnam time" do
    week = Date.new(2026, 12, 21)..Date.new(2026, 12, 27)
    assert_equal Time.zone.local(2026, 12, 24).end_of_day, Goal.cutoff("cot", week)
    assert_equal Time.zone.local(2026, 12, 27).end_of_day, Goal.cutoff("total", week)
    assert_raises(ArgumentError) { Goal.cutoff("friday", week) }
  end
end
