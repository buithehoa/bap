require "test_helper"

class CheckGoalsJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  WEEK = Date.new(2026, 12, 21)
  AFTER_COT = Time.zone.local(2026, 12, 25, 0, 5)
  AFTER_WEEK = Time.zone.local(2026, 12, 28, 0, 5)

  setup { travel_to AFTER_COT }

  test "saves whether the COT was reached" do
    missed, reached = add_goal(:one, :run, cot: 5, total: 20), add_goal(:two, :run, cot: 5, total: 20)
    stub_runs("access-one" => 4_990, "access-two" => 5_000)
    assert_no_enqueued_jobs { CheckGoalsJob.perform_now("cot") }
    assert_equal [ [ false, nil ], [ true, nil ] ], [ results(missed), results(reached) ]
  end

  test "saves whether the Total was reached when the week ends, and leaves the COT's result alone" do
    missed, reached = add_goal(:one, :run, cot: 5, total: 20), add_goal(:two, :run, cot: 5, total: 20)
    stub_runs("access-one" => 6_000, "access-two" => 1_000)
    CheckGoalsJob.perform_now("cot")
    travel_to AFTER_WEEK
    stub_runs("access-one" => 19_990, "access-two" => 20_000)
    CheckGoalsJob.perform_now("total")
    assert_equal [ [ true, false ], [ false, true ] ], [ results(missed), results(reached) ]
  end

  test "checks each goal on its own, in km or hours" do
    run, strength = add_goal(:one, :run, cot: 5, total: 20), add_goal(:one, :strength, cot: 1.5, total: 3)
    stub_strava(:activities, [ strava_activity("TrailRun", distance: 6_000), strava_activity("WeightTraining", moving_time: 5_399) ])
    CheckGoalsJob.perform_now("cot")
    assert_equal [ [ true, nil ], [ false, nil ] ], [ results(run), results(strength) ]
  end

  test "a member without any workouts missed their goals" do
    goal = add_goal(:one, :swim, cot: 1, total: 2)
    CheckGoalsJob.perform_now("cot")
    assert_equal [ false, nil ], results(goal)
  end

  test "asks Strava only for workouts from that week up to the cutoff, even when it runs late" do
    add_goal(:one, :run, cot: 5, total: 20)
    asked = []
    stub_strava(:activities) { |_token, after:, before:| asked << [ after, before ]; [] }
    travel_to Time.zone.local(2026, 12, 29, 8, 0)
    CheckGoalsJob.perform_now("cot", week_starts_on: WEEK)
    CheckGoalsJob.perform_now("total", week_starts_on: WEEK)
    monday = Time.zone.local(2026, 12, 21) - 1
    assert_equal [ [ monday, Time.zone.local(2026, 12, 25) ], [ monday, Time.zone.local(2026, 12, 28) ] ], asked
  end

  test "without a week it checks the last one whose cutoff has passed" do
    last_week, this_week = add_goal(:one, :run, cot: 5, total: 20, week: WEEK - 7), add_goal(:one, :run, cot: 5, total: 20)
    travel_to Time.zone.local(2026, 12, 24, 23, 59)
    CheckGoalsJob.perform_now("cot")
    CheckGoalsJob.perform_now("total")
    assert_equal [ [ false, false ], [ nil, nil ] ], [ results(last_week), results(this_week) ]
    travel_to Time.zone.local(2026, 12, 25, 0, 0)
    CheckGoalsJob.perform_now("cot")
    assert_equal [ false, nil ], results(this_week)
  end

  test "refuses a cutoff that hasn't passed" do
    goal = add_goal(:one, :run, cot: 5, total: 20)
    assert_raises(ArgumentError) { CheckGoalsJob.perform_now("total", week_starts_on: WEEK) }
    assert_equal [ nil, nil ], results(goal)
  end

  test "members without goals that week are skipped without asking Strava" do
    goal = add_goal(:one, :run, cot: 5, total: 20, week: WEEK - 7)
    stub_strava(:activities) { |*, **| flunk "called Strava" }
    CheckGoalsJob.perform_now("cot")
    assert_equal [ nil, nil ], results(goal)
  end

  test "a COT of 0 is reached without any workouts" do
    goal = add_goal(:one, :run, cot: 0, total: 20)
    stub_strava(:activities, [])
    CheckGoalsJob.perform_now("cot")
    assert_equal [ true, nil ], results(goal)
  end

  test "a goal without a COT is only checked on the Total" do
    goal = add_goal(:one, :run, cot: 5, total: 20)
    goal.update_column(:target_cot, nil) # saved before COT existed
    stub_strava(:activities) { |*, **| flunk "called Strava" }
    assert_no_enqueued_jobs { CheckGoalsJob.perform_now("cot") }
    assert_equal [ nil, nil ], results(goal)

    travel_to AFTER_WEEK
    stub_strava(:activities, [])
    CheckGoalsJob.perform_now("total")
    assert_equal [ nil, false ], results(goal)
  end

  test "a result is final: running again doesn't ask Strava or change anything" do
    goal = add_goal(:one, :run, cot: 5, total: 20)
    stub_runs("access-one" => 1_000)
    CheckGoalsJob.perform_now("cot")
    stub_strava(:activities) { |*, **| flunk "called Strava" }
    CheckGoalsJob.perform_now("cot")
    assert_equal [ false, nil ], results(goal)
  end

  test "a result saved by another run in the meantime is kept" do
    goal = add_goal(:one, :run, cot: 5, total: 20)
    stub_strava(:activities) { |*, **| goal.update_column(:cot_reached, true); [] }
    CheckGoalsJob.perform_now("cot")
    assert_equal [ true, nil ], results(goal)
  end

  test "when Strava fails for one member the others are saved, and only that member is tried again" do
    freeze_time
    one, two, three = %i[ one two facebook_no_email ].map { |user| add_goal(user, :run, cot: 5, total: 20) }
    [ [ StravaApi::Error, "502" ], [ RuntimeError, "surprise" ] ].each do |error|
      Goal.update_all(cot_reached: nil)
      stub_strava(:activities) { |token, **| token == "access-two" ? raise(*error) : [] }
      assert_enqueued_with(job: CheckGoalsJob, at: 15.minutes.from_now,
        args: [ "cot", { week_starts_on: WEEK, connection_ids: [ connections(:two_strava).id ], attempt: 1 } ]) do
        CheckGoalsJob.perform_now("cot")
      end
      assert_equal [ false, nil, false ], [ one, two, three ].map { |goal| results(goal).first }
    end

    asked = []
    stub_strava(:activities) { |token, **| asked << token; [] }
    assert_no_enqueued_jobs { CheckGoalsJob.perform_now("cot", week_starts_on: WEEK, connection_ids: [ connections(:two_strava).id ], attempt: 1) }
    assert_equal [ "access-two" ], asked
    assert_equal [ false, nil ], results(two)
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
    assert_enqueued_with(job: CheckGoalsJob, at: 30.minutes.from_now,
      args: [ "cot", { week_starts_on: WEEK, connection_ids: [ second.id, third.id ], attempt: 2 } ]) do
      CheckGoalsJob.perform_now("cot", attempt: 1)
    end
    assert_equal 2, asked.size
    assert_equal 1, Goal.where(cot_reached: false).count
  end

  test "after the last try it gives up, saves nothing and logs who wasn't checked" do
    goal = add_goal(:one, :run, cot: 5, total: 20)
    stub_strava(:activities) { |*, **| raise StravaApi::Error, "502" }
    log = capture_log do
      assert_no_enqueued_jobs { CheckGoalsJob.perform_now("cot", attempt: CheckGoalsJob::RETRY_WAITS.size) }
    end
    assert_equal [ nil, nil ], results(goal)
    assert_match(/gave up.*#{connections(:one_strava).id}/i, log)
  end

  test "a member who removed Bap on Strava is skipped and stays connected" do
    goal = add_goal(:one, :run, cot: 5, total: 20)
    stub_strava(:activities) { |*, **| raise StravaApi::Unauthorized }
    assert_no_enqueued_jobs { assert_no_difference("Connection.count") { CheckGoalsJob.perform_now("cot") } }
    assert_equal [ nil, nil ], results(goal)
  end

  test "runs at 00:05 Vietnam time, after the COT and after the week" do
    require "fugit"
    tasks = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")
    { "check_cot" => [ "cot", "Fri 00:05 +0700" ], "check_total" => [ "total", "Mon 00:05 +0700" ] }.each do |key, (type, time)|
      assert_equal [ "CheckGoalsJob", [ type ] ], tasks.fetch(key).values_at("class", "args")
      next_run = Time.zone.at(Fugit.parse(tasks[key]["schedule"]).next_time.to_i)
      assert_equal time, next_run.strftime("%a %H:%M %z")
    end
  end

  private
    def add_goal(user, type, cot:, total:, week: WEEK)
      users(user).goals.create!(activity_type: activity_types(type), target_cot: cot, target: total,
        starts_on: week, ends_on: week + 6)
    end

    # Meters run per access token.
    def stub_runs(meters)
      stub_strava(:activities) { |token, **| [ strava_activity("Run", distance: meters.fetch(token)) ] }
    end

    def results(goal)
      goal.reload.values_at(:cot_reached, :total_reached)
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
