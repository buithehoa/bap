# Saves who missed the COT ("cot") or the week's Total ("total"), just after that cutoff.
# A saved miss is final. Members are checked one at a time against fresh numbers from Strava;
# anyone who couldn't be checked is tried again later and is never recorded because of a failure.
class RecordMissedGoalsJob < ApplicationJob
  # About 16 hours in all. Growing, so a long outage doesn't use up Strava's daily limit.
  RETRY_WAITS = [ 15.minutes, 30.minutes, 1.hour, 2.hours, 4.hours, 8.hours ].freeze

  # The latest week whose cutoff has passed, unless given. connection_ids and attempt are for retries.
  def perform(deadline_type, week_starts_on: MissedGoal.latest_week(deadline_type), connection_ids: nil, attempt: 0)
    @deadline_type = deadline_type
    @week = week_starts_on.all_week(:monday)
    @cutoff = MissedGoal.cutoff(deadline_type, @week.begin)
    raise ArgumentError, "The #{deadline_type} cutoff of #{@week.begin} hasn't passed" unless Time.current > @cutoff

    unchecked = check(members(connection_ids))
    try_again(unchecked, attempt) if unchecked.any?
  end

  private
    # Those with goals to check. Everyone else is skipped without asking Strava.
    def members(connection_ids)
      connections = Connection.where(provider: "strava", user_id: goals.select(:user_id))
      connection_ids ? connections.where(id: connection_ids) : connections
    end

    # A goal without a COT, or added after it, has no COT to miss.
    def goals
      goals = Goal.for_period(@week)
      @deadline_type == "cot" ? goals.where.not(target_cot: nil).where(created_at: ..@cutoff) : goals
    end

    # Returns the ids of the connections that couldn't be checked.
    def check(connections)
      unchecked = []
      connections.find_each do |connection|
        record_misses(connection)
      rescue StravaApi::Unauthorized
        logger.warn("Missed goals not checked for connection #{connection.id}: Bap was removed on Strava")
      rescue StravaApi::RateLimited
        break unchecked.concat(connections.where(id: connection.id..).order(:id).ids)
      rescue StandardError => e
        logger.error("Missed goals not checked for connection #{connection.id}: #{e.class}: #{e.message}")
        unchecked << connection.id
      end
      unchecked
    end

    def record_misses(connection)
      missed = GoalProgress.lines(rows(connection), goals.where(user_id: connection.user_id).to_a)
        .select(&:goal).reject { |line| cot? ? line.cot_reached? : line.reached? }.map(&:goal)
      return if missed.empty?

      # Skips misses that are already saved.
      MissedGoal.insert_all(missed.map { |goal|
        { user_id: goal.user_id, activity_type_id: goal.activity_type_id, week_starts_on: @week.begin,
          deadline_type: @deadline_type, target: cot? ? goal.target_cot : goal.target }
      }, unique_by: %i[ user_id week_starts_on activity_type_id deadline_type ])
    end

    # Workouts count by their start time: from Monday 00:00 until midnight after the cutoff.
    def rows(connection)
      activities = StravaApi.activities(connection.access_token!, after: @week.begin.in_time_zone - 1, before: (@cutoff.to_date + 1).in_time_zone)
      WeeklySummary.rows(WeeklyTotal.sum_by_type(activities), activity_types)
    end

    def activity_types
      @activity_types ||= ProviderActivityType.lookup("strava")
    end

    def cot?
      @deadline_type == "cot"
    end

    def try_again(connection_ids, attempt)
      if (wait = RETRY_WAITS[attempt])
        self.class.set(wait: wait).perform_later(@deadline_type, week_starts_on: @week.begin, connection_ids: connection_ids, attempt: attempt + 1)
      else
        logger.error("Gave up checking missed goals (#{@deadline_type}, week of #{@week.begin}) for connections #{connection_ids.join(", ")}")
      end
    end
end
