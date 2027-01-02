# A goal a member didn't reach by a cutoff: the COT during the week, or the Total at its end.
# Saved by RecordMissedGoalsJob just after the cutoff, and final. It doesn't point to the goal,
# which can be edited or deleted later, and never holds how much was done.
class MissedGoal < ApplicationRecord
  DEADLINE_TYPES = %w[ cot total ].freeze

  belongs_to :user
  belongs_to :activity_type

  validates :week_starts_on, presence: true
  validates :deadline_type, inclusion: { in: DEADLINE_TYPES }, uniqueness: { scope: %i[ user_id week_starts_on activity_type_id ] }
  validates :target, numericality: { greater_than: 0 }

  # The last moment that counts, in the app's time zone.
  def self.cutoff(deadline_type, week_starts_on)
    case deadline_type
    when "cot" then Goal.cot(week_starts_on.all_week(:monday))
    when "total" then week_starts_on.end_of_week(:monday).in_time_zone.end_of_day
    else raise ArgumentError, "Unknown deadline type: #{deadline_type.inspect}"
    end
  end

  # The Monday of the latest week whose cutoff has passed.
  def self.latest_week(deadline_type, now = Time.current)
    this_week = now.in_time_zone.to_date.beginning_of_week(:monday)
    now > cutoff(deadline_type, this_week) ? this_week : this_week - 7
  end
end
