# Pairs the week's activity totals with the user's goals for the member page and the ranking.
module GoalProgress
  # goal is nil for a row without a target.
  Line = Data.define(:row, :goal) do
    delegate :name, to: :row

    # Meters or seconds done so far.
    def amount
      row.show_distance? ? row.distance_m : row.moving_time_s
    end

    def reached?
      goal.present? && amount >= goal.target_amount
    end

    # From 0 to 1, exact, so only a reached goal is 1. nil without a goal.
    def progress
      [ amount.to_r / goal.target_amount.to_r, 1r ].min if goal
    end
  end

  # One line per activity done or aimed for, in WeeklySummary's order.
  def self.lines(rows, goals)
    goals = goals.index_by(&:activity_type)
    not_started = (goals.keys - rows.map(&:activity_type)).map { |type| WeeklySummary::Row.not_started(type) }

    (rows + not_started).sort_by(&:sort_key).map { |row| Line.new(row: row, goal: goals[row.activity_type]) }
  end
end
