require "test_helper"

class WeeklySummaryTest < ActiveSupport::TestCase
  test "groups related types and sums distance or moving time" do
    rows = rows_for([
      total("Run", distance: 10_000, time: 3_000),
      total("TrailRun", distance: 12_345, time: 5_400),
      total("VirtualRun", distance: 5_000, time: 1_500),
      total("GravelRide", distance: 40_000, time: 5_000),
      total("WeightTraining", time: 2_700),
      total("Yoga", distance: 150, time: 1_800) # stray GPS on a time-only type
    ])

    assert_equal [ "Ride", "Run", "Strength", "Yoga" ], rows.map(&:name)
    run = rows.find { |r| r.name == "Run" }
    assert_equal [ 27_345.0, 9_900, true ], [ run.distance_m, run.moving_time_s, run.show_distance? ]
    assert_not rows.find { |r| r.name == "Yoga" }.show_distance?
    assert_not rows.find { |r| r.name == "Strength" }.show_distance?
  end

  test "a sport type Strava adds later gets its own row, shown by distance only if it has any" do
    rows = rows_for([ total("Hoverboard", distance: 900, time: 600), total("Meditation", time: 60) ])
    assert_equal [ [ "Hoverboard", true ], [ "Meditation", false ] ], rows.map { |r| [ r.name, r.show_distance? ] }
  end

  test "Swim, Ride and Run come first in that order, then the rest by name" do
    rows = rows_for([
      total("Yoga", time: 9_000),
      total("Run", distance: 1_000, time: 300),
      total("Hike", distance: 9_000, time: 8_000),
      total("Swim", distance: 500, time: 600),
      total("WeightTraining", time: 3_600),
      total("VirtualRide", distance: 30_000, time: 3_000)
    ])
    assert_equal [ "Swim", "Ride", "Run", "Hike", "Strength", "Yoga" ], rows.map(&:name)
  end

  test "Strava types without an activity type keep their own rows" do
    rows = rows_for([ total("Rowing", distance: 5_000), total("VirtualRow", distance: 3_000),
                      total("Tennis", distance: 40, time: 3_600) ])
    assert_equal [ [ "Rowing", true ], [ "Tennis", false ], [ "Virtual Row", true ] ], rows.map { |r| [ r.name, r.show_distance? ] }
    assert rows.all? { |r| r.activity_type.nil? }
  end

  test "an empty week has no rows" do
    assert_empty rows_for([])
  end

  private
    def rows_for(totals)
      WeeklySummary.rows(totals, ProviderActivityType.lookup("strava"))
    end

    def total(type, distance: 0, time: 0)
      { "type" => type, "distance_m" => distance.to_f, "moving_time_s" => time }
    end
end
