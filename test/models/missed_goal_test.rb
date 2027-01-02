require "test_helper"

class MissedGoalTest < ActiveSupport::TestCase
  WEEK = Date.new(2026, 12, 21)

  test "the cutoff is the end of the COT day or of the week, in Vietnam time" do
    assert_equal Time.zone.local(2026, 12, 24).end_of_day, MissedGoal.cutoff("cot", WEEK)
    assert_equal Time.zone.local(2026, 12, 27).end_of_day, MissedGoal.cutoff("total", WEEK)
    assert_raises(ArgumentError) { MissedGoal.cutoff("friday", WEEK) }
  end

  test "the latest week is the last one whose cutoff has passed" do
    { [ 2026, 12, 24, 23, 59 ] => %w[ 2026-12-14 2026-12-14 ], [ 2026, 12, 25, 0, 5 ] => %w[ 2026-12-21 2026-12-14 ],
      [ 2026, 12, 28, 0, 5 ] => %w[ 2026-12-21 2026-12-21 ] }.each do |time, weeks|
      now = Time.zone.local(*time)
      assert_equal weeks, MissedGoal::DEADLINE_TYPES.map { |type| MissedGoal.latest_week(type, now).to_s }, now.to_s
    end
  end

  test "the same miss can't be saved twice, but the COT and the Total are separate" do
    miss = create_miss
    assert_not miss.dup.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { miss.dup.save!(validate: false) }
    assert_difference("MissedGoal.count", 1) { create_miss(deadline_type: "total", target: 20) }
  end

  test "only known deadline types are saved" do
    assert_raises(ActiveRecord::RecordInvalid) { create_miss(deadline_type: "friday") }
  end

  test "deleting the goal keeps the miss, deleting the user removes it" do
    goal = users(:one).goals.create!(activity_type: activity_types(:run), target_cot: 5, target: 20, starts_on: WEEK, ends_on: WEEK + 6)
    create_miss
    assert_no_difference("MissedGoal.count") { goal.destroy! }
    assert_difference("MissedGoal.count", -1) { users(:one).destroy! }
  end

  private
    def create_miss(**attributes)
      MissedGoal.create!(user: users(:one), activity_type: activity_types(:run), week_starts_on: WEEK, deadline_type: "cot", target: 5, **attributes)
    end
end
