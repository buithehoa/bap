require "test_helper"

class RecordMissedGoalsJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  WEEK = Date.new(2026, 12, 21)
  AFTER_COT = Time.zone.local(2026, 12, 25, 0, 5)
  AFTER_WEEK = Time.zone.local(2026, 12, 28, 0, 5)

  setup { travel_to AFTER_COT }

  test "records a missed COT, and not a reached one" do
    add_goal(:one, :run, cot: 5, total: 20)
    add_goal(:two, :run, cot: 5, total: 20)
    stub_runs("access-one" => 4_990, "access-two" => 5_000)
    assert_no_enqueued_jobs { RecordMissedGoalsJob.perform_now("cot") }
    assert_equal [ [ "User One", "Run", WEEK, "cot", 5 ] ], misses
  end

  test "records a missed Total when the week ends and keeps the missed COT" do
    add_goal(:one, :run, cot: 5, total: 20)
    stub_runs("access-one" => 1_000)
    RecordMissedGoalsJob.perform_now("cot")
    travel_to AFTER_WEEK
    stub_runs("access-one" => 19_990)
    RecordMissedGoalsJob.perform_now("total")
    assert_equal [ [ "User One", "Run", WEEK, "cot", 5 ], [ "User One", "Run", WEEK, "total", 20 ] ], misses
  end

  test "checks each goal on its own, in km or hours" do
    add_goal(:one, :run, cot: 5, total: 20)
    add_goal(:one, :strength, cot: 1.5, total: 3)
    stub_strava(:activities, [ strava_activity("TrailRun", distance: 6_000), strava_activity("WeightTraining", moving_time: 5_399) ])
    RecordMissedGoalsJob.perform_now("cot")
    assert_equal [ [ "User One", "Strength", WEEK, "cot", 1.5 ] ], misses
  end

  test "a member without any workouts missed their goals" do
    add_goal(:one, :swim, cot: 1, total: 2)
    RecordMissedGoalsJob.perform_now("cot")
    assert_equal [ [ "User One", "Swim", WEEK, "cot", 1 ] ], misses
  end

  test "asks Strava only for workouts from that week up to the cutoff, even when it runs late" do
    add_goal(:one, :run, cot: 5, total: 20)
    asked = []
    stub_strava(:activities) { |_token, after:, before:| asked << [ after, before ]; [] }
    travel_to Time.zone.local(2026, 12, 29, 8, 0)
    RecordMissedGoalsJob.perform_now("cot", week_starts_on: WEEK)
    RecordMissedGoalsJob.perform_now("total", week_starts_on: WEEK)
    monday = Time.zone.local(2026, 12, 21) - 1
    assert_equal [ [ monday, Time.zone.local(2026, 12, 25) ], [ monday, Time.zone.local(2026, 12, 28) ] ], asked
  end

  test "refuses a cutoff that hasn't passed" do
    add_goal(:one, :run, cot: 5, total: 20)
    assert_raises(ArgumentError) { RecordMissedGoalsJob.perform_now("total", week_starts_on: WEEK) }
    assert_empty misses
  end

  test "members without goals that week are skipped without asking Strava" do
    add_goal(:one, :run, cot: 5, total: 20, week: WEEK - 7)
    stub_strava(:activities) { |*, **| flunk "called Strava" }
    RecordMissedGoalsJob.perform_now("cot")
    assert_empty misses
  end

  test "a goal without a COT, or added after it, is only checked on the Total" do
    add_goal(:one, :run, cot: 5, total: 20).update_column(:target_cot, nil) # saved before COT existed
    add_goal(:two, :run, cot: 5, total: 20).update_column(:created_at, Time.zone.local(2026, 12, 25, 0, 1))
    stub_strava(:activities) { |*, **| flunk "called Strava" }
    assert_no_enqueued_jobs { RecordMissedGoalsJob.perform_now("cot") }
    assert_empty misses

    travel_to AFTER_WEEK
    stub_strava(:activities, [])
    RecordMissedGoalsJob.perform_now("total")
    assert_equal [ 20, 20 ], misses.map(&:last)
  end

  test "running twice changes nothing, even if the goal was edited in between" do
    goal = add_goal(:one, :run, cot: 5, total: 20)
    2.times { RecordMissedGoalsJob.perform_now("cot") }
    goal.update!(target_cot: 7)
    RecordMissedGoalsJob.perform_now("cot")
    assert_equal [ [ "User One", "Run", WEEK, "cot", 5 ] ], misses
  end

  test "when Strava fails for one member the others are recorded, and only that member is tried again" do
    freeze_time
    %i[ one two facebook_no_email ].each { |user| add_goal(user, :run, cot: 5, total: 20) }
    [ [ StravaApi::Error, "502" ], [ RuntimeError, "surprise" ] ].each do |error|
      MissedGoal.delete_all
      stub_strava(:activities) { |token, **| token == "access-two" ? raise(*error) : [] }
      assert_enqueued_with(job: RecordMissedGoalsJob, at: 15.minutes.from_now,
        args: [ "cot", { week_starts_on: WEEK, connection_ids: [ connections(:two_strava).id ], attempt: 1 } ]) do
        RecordMissedGoalsJob.perform_now("cot")
      end
      assert_equal [ "Facebook Person", "User One" ], misses.map { |miss| miss.first.to_s }.sort
    end

    asked = []
    stub_strava(:activities) { |token, **| asked << token; [] }
    assert_no_enqueued_jobs { RecordMissedGoalsJob.perform_now("cot", week_starts_on: WEEK, connection_ids: [ connections(:two_strava).id ], attempt: 1) }
    assert_equal [ "access-two" ], asked
    assert_equal 3, MissedGoal.count
  end

  test "at Strava's request limit it stops asking and continues later with the rest" do
    freeze_time
    %i[ one two facebook_no_email ].each { |user| add_goal(user, :run, cot: 5, total: 20) }
    _first, second, third = Connection.order(:id).to_a
    asked = []
    stub_strava(:activities) do |token, **|
      asked << token
      raise StravaApi::RateLimited, "429" if token == second.access_token
      []
    end
    assert_enqueued_with(job: RecordMissedGoalsJob, at: 30.minutes.from_now,
      args: [ "cot", { week_starts_on: WEEK, connection_ids: [ second.id, third.id ], attempt: 2 } ]) do
      RecordMissedGoalsJob.perform_now("cot", attempt: 1)
    end
    assert_equal 2, asked.size
    assert_equal 1, MissedGoal.count
  end

  test "after the last try it gives up, records nothing and logs who wasn't checked" do
    add_goal(:one, :run, cot: 5, total: 20)
    stub_strava(:activities) { |*, **| raise StravaApi::Error, "502" }
    log = capture_log do
      assert_no_enqueued_jobs { RecordMissedGoalsJob.perform_now("cot", attempt: RecordMissedGoalsJob::RETRY_WAITS.size) }
    end
    assert_empty misses
    assert_match(/gave up.*#{connections(:one_strava).id}/i, log)
  end

  test "a member who removed Bap on Strava is skipped and stays connected" do
    add_goal(:one, :run, cot: 5, total: 20)
    stub_strava(:activities) { |*, **| raise StravaApi::Unauthorized }
    assert_no_enqueued_jobs { assert_no_difference("Connection.count") { RecordMissedGoalsJob.perform_now("cot") } }
    assert_empty misses
  end

  test "runs at 00:05 Vietnam time, after the COT and after the week" do
    require "fugit"
    tasks = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")
    { "record_missed_cot" => [ "cot", "Fri 00:05 +0700" ], "record_missed_total" => [ "total", "Mon 00:05 +0700" ] }.each do |key, (type, time)|
      assert_equal [ "RecordMissedGoalsJob", [ type ] ], tasks.fetch(key).values_at("class", "args")
      next_run = Time.zone.at(Fugit.parse(tasks[key]["schedule"]).next_time.to_i)
      assert_equal time, next_run.strftime("%a %H:%M %z")
    end
  end

  private
    def add_goal(user, type, cot:, total:, week: WEEK)
      users(user).goals.create!(activity_type: activity_types(type), target_cot: cot, target: total,
        starts_on: week, ends_on: week + 6, created_at: week.in_time_zone + 8.hours)
    end

    # Meters run per access token.
    def stub_runs(meters)
      stub_strava(:activities) { |token, **| [ strava_activity("Run", distance: meters.fetch(token)) ] }
    end

    def misses
      MissedGoal.order(:id).map { |miss| [ miss.user.name, miss.activity_type.name, miss.week_starts_on, miss.deadline_type, miss.target ] }
    end

    def capture_log
      io = StringIO.new
      logger = ActiveSupport::Logger.new(io)
      Rails.logger.broadcast_to(logger)
      yield
      io.string
    ensure
      Rails.logger.stop_broadcasting_to(logger)
    end
end
