# A user's target for one activity over a period: "Run 15 km, Mon 21 – Sun 27 Dec".
# The target is in the activity's unit (km or hours).
class Goal < ApplicationRecord
  # Named after WeeklySummary's groups, which decide what counts toward each.
  UNITS = { "Run" => "km", "Ride" => "km", "Swim" => "km", "Strength" => "h", "Yoga" => "h" }.freeze
  ACTIVITIES = UNITS.keys.freeze
  MAX_TARGET = { "km" => 1_000, "h" => 7 * 24 }.freeze

  belongs_to :user

  scope :for_period, ->(period) { where(starts_on: period.begin, ends_on: period.end) }

  validates :activity, inclusion: { in: ACTIVITIES, message: "isn't one Bap supports" }
  validates :activity, uniqueness: { scope: %i[ user_id starts_on ends_on ], message: "already has a goal this week" }
  validates :starts_on, presence: true
  validates :ends_on, comparison: { greater_than_or_equal_to: :starts_on }, if: :starts_on
  validates :target, numericality: { greater_than: 0, less_than_or_equal_to: ->(goal) { MAX_TARGET.fetch(goal.unit, 1_000) } }

  # This week, Monday to Sunday, in the app's time zone.
  def self.current_period
    Time.zone.today.all_week(:monday)
  end

  # Vietnamese decimals use a comma: "1,5" is 1.5.
  def target=(value)
    super(value.is_a?(String) ? value.strip.tr(",", ".") : value)
  end

  def period
    starts_on..ends_on
  end

  def unit
    UNITS[activity]
  end

  def distance?
    unit == "km"
  end

  # In meters or seconds, to compare with WeeklySummary's totals.
  def target_amount
    target * (distance? ? 1_000 : 3_600)
  end
end
