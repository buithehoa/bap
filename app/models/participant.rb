# A member's week as other members see it: their goals, saved totals and progress.
# Everyone with a Strava connection is one. Reading it never calls Strava.
class Participant
  CORNS = 5

  attr_reader :user, :goals, :lines, :updated_at

  def self.this_week
    build(Connection.where(provider: "strava"))
  end

  # By user id. Raises ActiveRecord::RecordNotFound for a user without a Strava connection.
  def self.find(user_id)
    build([ Connection.find_by!(provider: "strava", user_id: user_id) ]).sole
  end

  # The number of queries stays the same however many members there are.
  def self.build(connections)
    connections = connections.to_a
    ActiveRecord::Associations::Preloader.new(records: connections, associations: :user).call
    goals = Goal.where(user_id: connections.map(&:user_id)).for_period(Goal.current_period).group_by(&:user_id)
    totals = WeeklyTotal.current.where(connection_id: connections.map(&:id)).index_by(&:connection_id)
    activity_types = ProviderActivityType.lookup("strava")

    connections.map do |connection|
      new(user: connection.user, goals: goals.fetch(connection.user_id, []), weekly_total: totals[connection.id], activity_types: activity_types)
    end
  end
  private_class_method :build

  def initialize(user:, goals:, weekly_total:, activity_types:)
    @user = user
    @goals = goals
    @updated_at = weekly_total&.fetched_at
    @lines = weekly_total ? GoalProgress.lines(WeeklySummary.rows(weekly_total.totals, activity_types), goals) : []
  end

  # Toward the whole week's goals: the average, from 0 to 1, each goal counting for at most 1.
  # nil without goals or without current totals.
  def progress
    average(goals, &:progress)
  end

  # The same toward what is due next: the COTs until the cutoff, then the Totals.
  # Before the cutoff, goals with a COT of 0 are left out. With only those, nothing is due,
  # so the COT is reached.
  def due_progress
    due = goals.reject(&:nothing_due_yet?)
    return average(due, &:due_progress) if due.any?

    1r if goals.any? && updated_at
  end

  # Of what is due next. Rounded down, so 100% means every goal's COT (or Total) is reached.
  def percent
    (due_progress * 100).floor if due_progress
  end

  # Of the whole week. Rounded down, so five corns always mean finished.
  def corns
    (progress * CORNS).floor if progress
  end

  private
    def average(goals, &progress)
      return if goals.empty? || updated_at.nil?

      lines.select { |line| goals.include?(line.goal) }.sum(&progress) / goals.size
    end
end
