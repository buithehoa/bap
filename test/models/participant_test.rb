require "test_helper"

class ParticipantTest < ActiveSupport::TestCase
  test "progress is the average over goals, each capped at 100%" do
    add_goal(users(:one), "Run", 10)
    add_goal(users(:one), "Swim", 2)
    save_totals(:one_strava, ran(30_000), swam(500)) # 300% and 25%
    participant = Participant.find(users(:one).id)
    assert_equal Rational(5, 8), participant.progress
    assert_equal [ 62, 3 ], [ participant.percent, participant.corns ]
  end

  test "corns and percent round down, so five corns means finished" do
    add_goal(users(:one), "Run", 10)
    { 0 => [ 0, 0 ], 1_999 => [ 19, 0 ], 2_000 => [ 20, 1 ], 9_990 => [ 99, 4 ], 10_000 => [ 100, 5 ] }.each do |meters, expected|
      WeeklyTotal.delete_all
      save_totals(:one_strava, ran(meters))
      participant = Participant.find(users(:one).id)
      assert_equal expected, [ participant.percent, participant.corns ], "#{meters} m"
    end
  end

  test "there is no progress without goals or without current totals" do
    save_totals(:one_strava, ran(5_000))
    add_goal(users(:two), "Run", 10)
    assert_nil Participant.find(users(:one).id).progress
    assert_nil Participant.find(users(:two).id).progress
    assert_nil Participant.find(users(:two).id).updated_at
    assert_empty Participant.find(users(:two).id).lines
  end

  test "an empty week with a goal is 0%" do
    add_goal(users(:one), "Run", 10)
    save_totals(:one_strava)
    assert_equal 0, Participant.find(users(:one).id).percent
  end

  test "this_week lists everyone with a Strava connection, in a fixed number of queries" do
    add_goal(users(:one), "Run", 10)
    save_totals(:one_strava, ran(5_000))
    assert_equal users(:one, :two, :facebook_no_email).to_set, Participant.this_week.map(&:user).to_set
    before = count_queries { Participant.this_week.each(&:progress) }
    users(:not_connected).connections.create!(provider: "strava", uid: "1004", access_token: "a", refresh_token: "r", expires_at: 1.day.from_now)
    add_goal(users(:not_connected), "Run", 10)
    assert_equal before, count_queries { Participant.this_week.each(&:progress) }
  end

  test "find is a 404 for a user without a connection" do
    assert_raises(ActiveRecord::RecordNotFound) { Participant.find(users(:not_connected).id) }
  end

  private
    def add_goal(user, activity, target)
      period = Goal.current_period
      user.goals.create!(activity_type: ActivityType.find_by!(name: activity), target: target, target_cot: 1, starts_on: period.begin, ends_on: period.end)
    end

    def save_totals(connection, *entries)
      connections(connection).weekly_totals.create!(week_starts_on: Goal.current_period.begin, totals: entries, fetched_at: Time.current)
    end

    def ran(meters) = { type: "Run", distance_m: meters, moving_time_s: 0 }
    def swam(meters) = { type: "Swim", distance_m: meters, moving_time_s: 0 }

    def count_queries(&block)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
      count
    end
end
