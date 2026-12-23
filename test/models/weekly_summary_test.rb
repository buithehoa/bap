require "test_helper"

class WeeklySummaryTest < ActiveSupport::TestCase
  # Thursday 3 Dec 2026, 10:00 in Ho Chi Minh (03:00 UTC). The week started Monday 30 Nov 00:00 there.
  setup do
    travel_to Time.zone.local(2026, 12, 3, 10, 0)
    @connection = connections(:one_strava)
    @connection.update!(expires_at: 1.day.from_now)
  end

  def rows_for(activities)
    stub_strava(:activities, activities)
    WeeklySummary.new(@connection).rows
  end

  test "the app's week is Monday to Sunday in Ho Chi Minh time" do
    assert_equal "Asia/Ho_Chi_Minh", Time.zone.tzinfo.name
    summary = WeeklySummary.new(@connection)
    assert_equal Time.zone.local(2026, 11, 30), summary.week_start
    assert_equal "2026-11-29T17:00:00Z", summary.week_start.utc.iso8601
  end

  test "asks Strava for activities since Monday 00:00 Ho Chi Minh time until now" do
    asked = nil
    stub_strava(:activities) { |token, after:, before:| asked = [ token, after, before ]; [] }
    WeeklySummary.new(@connection).rows
    assert_equal "access-one", asked[0]
    assert_equal Time.zone.local(2026, 11, 30) - 1, asked[1]
    assert_equal Time.current, asked[2]
  end

  test "groups related types and sums distance or moving time" do
    rows = rows_for([
      strava_activity("Run", distance: 10_000, moving_time: 3_000),
      strava_activity("TrailRun", distance: 12_345, moving_time: 5_400),
      strava_activity("VirtualRun", distance: 5_000, moving_time: 1_500),
      strava_activity("GravelRide", distance: 40_000, moving_time: 5_000),
      strava_activity("WeightTraining", moving_time: 2_700),
      strava_activity("Yoga", distance: 150, moving_time: 1_800) # stray GPS on a time-only type
    ])

    assert_equal [ "Ride", "Run", "Strength", "Yoga" ], rows.map(&:name)
    run = rows.find { |r| r.name == "Run" }
    assert_equal [ 27_345.0, 9_900, true ], [ run.distance_m, run.moving_time_s, run.show_distance? ]
    assert_not rows.find { |r| r.name == "Yoga" }.show_distance?
    assert_not rows.find { |r| r.name == "Strength" }.show_distance?
  end

  test "a sport type Strava adds later gets its own row, shown by distance only if it has any" do
    rows = rows_for([ strava_activity("Hoverboard", distance: 900, moving_time: 600), strava_activity("Meditation", moving_time: 60) ])
    assert_equal [ [ "Hoverboard", true ], [ "Meditation", false ] ], rows.map { |r| [ r.name, r.show_distance? ] }
  end

  test "an activity from before Monday 00:00 Ho Chi Minh time is left out" do
    rows = rows_for([ strava_activity("Run", distance: 1_000, start_date: Time.zone.local(2026, 11, 29, 23, 59)),
                      strava_activity("Run", distance: 2_000, start_date: Time.zone.local(2026, 11, 30, 0, 0)) ])
    assert_equal 2_000.0, rows.sole.distance_m
  end

  test "Swim, Ride and Run come first in that order, then the rest by name" do
    rows = rows_for([
      strava_activity("Yoga", moving_time: 9_000),
      strava_activity("Run", distance: 1_000, moving_time: 300),
      strava_activity("Hike", distance: 9_000, moving_time: 8_000),
      strava_activity("Swim", distance: 500, moving_time: 600),
      strava_activity("WeightTraining", moving_time: 3_600),
      strava_activity("VirtualRide", distance: 30_000, moving_time: 3_000)
    ])
    assert_equal [ "Swim", "Ride", "Run", "Hike", "Strength", "Yoga" ], rows.map(&:name)
  end

  test "Strava types without an activity type keep their own rows" do
    rows = rows_for([ strava_activity("Rowing", distance: 5_000), strava_activity("VirtualRow", distance: 3_000),
                      strava_activity("Tennis", distance: 40, moving_time: 3_600) ])
    assert_equal [ [ "Rowing", true ], [ "Tennis", false ], [ "Virtual Row", true ] ], rows.map { |r| [ r.name, r.show_distance? ] }
    assert rows.all? { |r| r.activity_type.nil? }
  end

  test "an empty week has no rows" do
    assert_empty rows_for([])
  end

  test "caches the week for 10 minutes per connection, and expire refetches" do
    with_memory_cache do
      calls = 0
      stub_strava(:activities) { |*, **| calls += 1; [ strava_activity("Run", distance: 1_000) ] }
      summary = WeeklySummary.new(@connection)
      2.times { summary.rows }
      assert_equal 1, calls

      travel 11.minutes
      WeeklySummary.new(@connection).rows
      assert_equal 2, calls

      WeeklySummary.new(@connection).expire
      WeeklySummary.new(@connection).rows
      assert_equal 3, calls
    end
  end

  test "a Strava failure isn't cached" do
    with_memory_cache do
      stub_strava(:activities) { |*, **| raise StravaApi::Error, "down" }
      assert_raises(StravaApi::Error) { WeeklySummary.new(@connection).rows }
      stub_strava(:activities, [ strava_activity("Swim", distance: 1_500) ])
      assert_equal [ "Swim" ], WeeklySummary.new(@connection).rows.map(&:name)
    end
  end

  def with_memory_cache
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = original
  end
end
