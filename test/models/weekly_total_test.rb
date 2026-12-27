require "test_helper"

class WeeklyTotalTest < ActiveSupport::TestCase
  # Thursday 24 Dec 2026. This week started Monday 21 Dec, last week Monday 14 Dec.
  setup do
    travel_to Time.zone.local(2026, 12, 24, 10)
    @connection = connections(:one_strava)
    @connection.update!(expires_at: 2.weeks.from_now)
  end

  test "the database deletes totals with their connection, even without the model's help" do
    WeeklyTotal.refresh!(@connection)
    assert_difference("WeeklyTotal.count", -2) { Connection.where(id: @connection.id).delete_all }
  end

  test "one request saves this week and last week, one entry per Strava type" do
    asked = []
    stub_strava(:activities) do |_token, after:, before:|
      asked << [ after, before ]
      [ strava_activity("Run", distance: 9_000, moving_time: 3_000),
        strava_activity("Run", distance: 200, moving_time: 100, start_date: Time.zone.local(2026, 12, 21, 0, 0)),
        strava_activity("Swim", distance: 1_500, moving_time: 1_800, start_date: Time.zone.local(2026, 12, 20, 23, 59)),
        strava_activity("Ride", distance: 5_000, start_date: Time.zone.local(2026, 12, 13, 23, 59)) ]
    end
    WeeklyTotal.refresh!(@connection)

    assert_equal [ [ Time.zone.local(2026, 12, 14) - 1, Time.current ] ], asked
    assert_equal [ { "type" => "Run", "distance_m" => 9_200.0, "moving_time_s" => 3_100 } ], totals_for("2026-12-21")
    assert_equal [ { "type" => "Swim", "distance_m" => 1_500.0, "moving_time_s" => 1_800 } ], totals_for("2026-12-14")
  end

  test "refreshing again overwrites both rows, so deleted workouts disappear" do
    stub_strava(:activities, [ strava_activity("Run", distance: 9_000) ])
    WeeklyTotal.refresh!(@connection)
    stub_strava(:activities, [])
    assert_no_difference("WeeklyTotal.count") { WeeklyTotal.refresh!(@connection) }
    assert_equal [], totals_for("2026-12-21")
  end

  test "a Strava failure keeps what was saved" do
    stub_strava(:activities, [ strava_activity("Run", distance: 9_000) ])
    WeeklyTotal.refresh!(@connection)
    stub_strava(:activities) { |*, **| raise StravaApi::Error, "502" }
    assert_raises(StravaApi::Error) { WeeklyTotal.refresh!(@connection) }
    assert_equal 9_000.0, totals_for("2026-12-21").sole["distance_m"]
  end

  test "refresh_if_stale! asks Strava only when totals are over 10 minutes old" do
    calls = 0
    stub_strava(:activities) { |*, **| calls += 1; [] }
    2.times { WeeklyTotal.refresh_if_stale!(@connection) }
    assert_equal 1, calls
    travel 11.minutes
    WeeklyTotal.refresh_if_stale!(@connection)
    assert_equal 2, calls
  end

  test "at 03:00 on Monday in Vietnam the new week has started" do
    travel_to Time.zone.local(2026, 12, 27, 23, 58)
    WeeklyTotal.refresh!(@connection)
    travel_to Time.zone.local(2026, 12, 28, 0, 1) # 3 minutes later, but a new week
    assert_empty WeeklyTotal.current
    WeeklyTotal.refresh_if_stale!(@connection)
    travel_to Time.zone.local(2026, 12, 28, 3)
    assert_equal Date.new(2026, 12, 28), WeeklyTotal.current.sole.week_starts_on
    assert_equal Goal.current_period.begin, WeeklyTotal.current.sole.week_starts_on
  end

  test "totals over 48 hours old are neither current nor kept, and older weeks are deleted" do
    save = ->(connection, week, fetched_at) { connections(connection).weekly_totals.create!(week_starts_on: week, totals: [], fetched_at: fetched_at) }
    save.(:one_strava, "2026-12-21", 47.hours.ago)
    save.(:one_strava, "2026-12-14", 47.hours.ago)
    save.(:one_strava, "2026-12-07", 1.hour.ago)
    save.(:two_strava, "2026-12-21", 49.hours.ago)
    assert_equal [ connections(:one_strava) ], WeeklyTotal.current.map(&:connection)
    assert_equal 2, WeeklyTotal.delete_outdated
    assert_equal %w[ 2026-12-14 2026-12-21 ], WeeklyTotal.order(:week_starts_on).map { |t| t.week_starts_on.iso8601 }
  end

  test "disconnecting deletes the totals" do
    WeeklyTotal.refresh!(@connection)
    assert_difference("WeeklyTotal.count", -2) { @connection.destroy! }
  end

  private
    def totals_for(week)
      @connection.weekly_totals.find_by!(week_starts_on: week).totals
    end
end
