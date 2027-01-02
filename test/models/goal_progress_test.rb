require "test_helper"

class GoalProgressTest < ActiveSupport::TestCase
  test "the first bar fills up to the COT, the second with the rest" do
    { 0 => [ [ 0, 5_000 ], [ 0, 15_000 ] ], 3 => [ [ 3_000, 5_000 ], [ 0, 15_000 ] ], 5 => [ [ 5_000, 5_000 ], [ 0, 15_000 ] ],
      8 => [ [ 5_000, 5_000 ], [ 3_000, 15_000 ] ], 20 => [ [ 5_000, 5_000 ], [ 15_000, 15_000 ] ], 30 => [ [ 5_000, 5_000 ], [ 15_000, 15_000 ] ] }.each do |km, bars|
      assert_equal bars, line(km, cot: 5, total: 20).bars.map { |bar| [ bar.value, bar.max ] }, "#{km} km"
    end
    assert_equal [ "Run COT", "Run rest of week" ], line(3, cot: 5, total: 20).bars.map(&:label)
  end

  test "one bar when the COT equals the total or is 0, or there is no COT" do
    [ 20, 0, nil ].each { |cot| assert_equal [ [ "Run goal", 8_000, 20_000 ] ], line(8, cot: cot, total: 20).bars.map { |bar| [ bar.label, bar.value, bar.max ] } }
  end

  test "no bars without a goal" do
    assert_empty GoalProgress::Line.new(row: row(3), goal: nil).bars
  end

  private
    def line(km, cot:, total:)
      goal = Goal.new(activity_type: activity_types(:run), target: total, target_cot: cot)
      GoalProgress::Line.new(row: row(km), goal: goal)
    end

    def row(km)
      WeeklySummary::Row.new(name: "Run", distance_m: km * 1_000.0, moving_time_s: 0, show_distance: true, activity_type: activity_types(:run))
    end
end
