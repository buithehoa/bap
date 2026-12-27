require "test_helper"

class RefreshWeeklyTotalsJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "carries on when a revoked connection can't be removed" do
    connections(:one_strava).weekly_totals.create!(week_starts_on: Goal.current_period.begin, totals: [], fetched_at: 49.hours.ago)
    asked = []
    stub_strava(:activities) { |token, **| asked << token; raise StravaApi::Unauthorized }
    Connection.define_method(:destroy!) { raise ActiveRecord::StatementInvalid, "database is locked" }
    RefreshWeeklyTotalsJob.perform_now
    assert_equal %w[ access-one access-three access-two ], asked.sort
    assert_equal 0, WeeklyTotal.count
  ensure
    Connection.remove_method(:destroy!)
  end

  test "refreshes everyone, even when one member fails, and forgets revoked connections" do
    revoked = connections(:two_strava)
    stub_strava(:activities) do |token, **|
      raise StravaApi::Error, "502" if token == "access-one"
      raise StravaApi::Unauthorized if token == "access-two"
      [ strava_activity("Run", distance: 5_000) ]
    end
    RefreshWeeklyTotalsJob.perform_now
    assert_equal [ connections(:facebook_no_email_strava) ], WeeklyTotal.current.map(&:connection)
    assert Connection.exists?(connections(:one_strava).id)
    assert_not Connection.exists?(revoked.id)
  end

  test "deletes outdated totals" do
    stub_strava(:activities) { |*, **| raise StravaApi::Error, "502" }
    connections(:one_strava).weekly_totals.create!(week_starts_on: Goal.current_period.begin, totals: [], fetched_at: 49.hours.ago)
    assert_difference("WeeklyTotal.count", -1) { RefreshWeeklyTotalsJob.perform_now }
  end

  test "runs every day at 04:00 Vietnam time" do
    require "fugit"
    task = YAML.load_file(Rails.root.join("config/recurring.yml")).dig("production", "refresh_weekly_totals")
    assert_equal "RefreshWeeklyTotalsJob", task["class"]
    next_run = Time.zone.at(Fugit.parse(task["schedule"]).next_time.to_i) # Time.zone is Vietnam, whatever the machine's zone
    assert_equal "04:00 +0700", next_run.strftime("%H:%M %z")
  end

  test "the first production deploy queues one refresh, and other environments don't" do
    require Rails.root.join("db/migrate/20261227100000_fill_weekly_totals")
    original = Rails.env
    assert_no_enqueued_jobs { FillWeeklyTotals.new.up }
    Rails.env = "production"
    assert_enqueued_jobs(1, only: RefreshWeeklyTotalsJob) { FillWeeklyTotals.new.up }
  ensure
    Rails.env = original
  end
end
