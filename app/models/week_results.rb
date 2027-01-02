# Who missed the COT or the Total in one week, for the Missed Goals page.
# Members who missed nothing, or weren't checked, aren't in it. Never calls Strava.
class WeekResults
  # cot and total: false if any goal was missed, true if every checked goal was reached,
  # nil if none was checked.
  Row = Data.define(:user, :cot, :total)

  attr_reader :period

  # week is the Monday as in "2026-12-21". Anything else, or a week without results, gives the
  # newest week with results. nil when there are none yet.
  def self.find(week)
    monday = Goal.checked.where(starts_on: parse(week)).pick(:starts_on) || Goal.checked.maximum(:starts_on)
    new(monday) if monday
  end

  def self.parse(week)
    Date.iso8601(week.to_s)
  rescue ArgumentError # Date::Error, and the plain one for very long text
    nil
  end
  private_class_method :new, :parse

  def initialize(monday)
    @period = monday.all_week(:monday)
  end

  # Mondays, skipping weeks without results. nil at the ends.
  def previous_week
    Goal.checked.where(starts_on: ...period.begin).maximum(:starts_on)
  end

  def next_week
    Goal.checked.where(starts_on: (period.begin + 1)..).minimum(:starts_on)
  end

  def rows
    goals = Goal.where(starts_on: period.begin)
    goals.where(user_id: goals.missed.select(:user_id)).includes(:user).group_by(&:user)
      .map { |user, goals| Row.new(user: user, cot: result(goals.map(&:cot_reached)), total: result(goals.map(&:total_reached))) }
      .sort_by { |row| row.user.name_sort_key }
  end

  private
    def result(reached)
      checked = reached.compact
      checked.all? unless checked.empty?
    end
end
