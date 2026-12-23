# Pairs the week's activity totals with the user's goals for the dashboard.
module GoalProgress
  # goal is nil for an activity without a target.
  Line = Data.define(:row, :goal) do
    delegate :name, to: :row

    # Meters or seconds done so far.
    def amount
      row.show_distance? ? row.distance_m : row.moving_time_s
    end

    def reached?
      goal.present? && amount >= goal.target_amount
    end
  end

  # One line per activity done or aimed for, in WeeklySummary's order.
  def self.lines(rows, goals)
    rows = rows.index_by(&:name)
    goals = goals.index_by(&:activity)

    (rows.keys | goals.keys).sort_by { |name| WeeklySummary.sort_key(name) }.map do |name|
      Line.new(row: rows[name] || nothing_done(goals[name]), goal: goals[name])
    end
  end

  def self.nothing_done(goal)
    WeeklySummary::Row.new(name: goal.activity, distance_m: 0, moving_time_s: 0, show_distance: goal.distance?)
  end
  private_class_method :nothing_done
end
