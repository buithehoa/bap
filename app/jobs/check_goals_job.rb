# Saves on each goal whether it was reached at a cutoff: the COT ("cot") or the week's Total
# ("total"). Runs just after the cutoff, and a saved result is final. Members are checked one at a
# time against fresh numbers from Strava; anyone who couldn't be checked is tried again later and
# is never marked as missed because of a failure.
class CheckGoalsJob < ApplicationJob
  # About 16 hours in all. Growing, so a long outage doesn't use up Strava's daily limit.
  RETRY_WAITS = [ 15.minutes, 30.minutes, 1.hour, 2.hours, 4.hours, 8.hours ].freeze

  # Without a week it's the last one whose cutoff has passed. connection_ids and attempt are for retries.
  def perform(type, week_starts_on: nil, connection_ids: nil, attempt: 0)
    @type = type
    @week = week_starts_on ? week_starts_on.all_week(:monday) : latest_week
    raise ArgumentError, "The #{type} cutoff of #{@week.begin} hasn't passed" unless Time.current > cutoff

    unchecked = check(members(connection_ids))
    try_again(unchecked, attempt) if unchecked.any?
  end

  private
    def cutoff
      Goal.cutoff(@type, @week)
    end

    def latest_week
      this_week = Goal.current_period
      Time.current > Goal.cutoff(@type, this_week) ? this_week : (this_week.begin - 7).all_week(:monday)
    end

    def cot?
      @type == "cot"
    end

    def column
      cot? ? :cot_reached : :total_reached
    end

    # Those with goals to check. Everyone else is skipped without asking Strava.
    def members(connection_ids)
      connections = Connection.where(provider: "strava", user_id: unchecked_goals.select(:user_id))
      connection_ids ? connections.where(id: connection_ids) : connections
    end

    # Goals saved before COT existed have no COT to check.
    def unchecked_goals
      goals = Goal.for_period(@week).where(column => nil)
      cot? ? goals.where.not(target_cot: nil) : goals
    end

    # Returns the ids of the connections that couldn't be checked.
    def check(connections)
      unchecked = []
      connections.find_each do |connection|
        save_results(connection)
      rescue StravaApi::Unauthorized
        logger.warn("Goals not checked for connection #{connection.id}: Bap was removed on Strava")
      rescue StravaApi::RateLimited
        break unchecked.concat(connections.where(id: connection.id..).order(:id).ids)
      rescue StandardError => e
        logger.error("Goals not checked for connection #{connection.id}: #{e.class}: #{e.message}")
        unchecked << connection.id
      end
      unchecked
    end

    def save_results(connection)
      goals = unchecked_goals.where(user_id: connection.user_id).to_a
      lines = GoalProgress.lines(rows(connection), goals).select(&:goal)

      Goal.transaction do
        lines.each do |line|
          reached = cot? ? line.cot_reached? : line.reached?
          # Only if it's still empty: a saved result never changes.
          Goal.where(id: line.goal.id, column => nil).update_all(column => reached, updated_at: Time.current)
        end
      end
    end

    # Workouts count by their start time: from Monday 00:00 until midnight after the cutoff.
    def rows(connection)
      activities = StravaApi.activities(connection.access_token!, after: @week.begin.in_time_zone - 1, before: (cutoff.to_date + 1).in_time_zone)
      WeeklySummary.rows(WeeklyTotal.sum_by_type(activities), activity_types)
    end

    def activity_types
      @activity_types ||= ProviderActivityType.lookup("strava")
    end

    def try_again(connection_ids, attempt)
      if (wait = RETRY_WAITS[attempt])
        self.class.set(wait: wait).perform_later(@type, week_starts_on: @week.begin, connection_ids: connection_ids, attempt: attempt + 1)
      else
        logger.error("Gave up checking goals (#{@type}, week of #{@week.begin}) for connections #{connection_ids.join(", ")}")
      end
    end
end
