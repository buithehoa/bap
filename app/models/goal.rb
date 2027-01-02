# A user's target for one activity type over a period: "Run 15 km, Mon 21 – Sun 27 Dec".
# The target is the week's total, and target_cot is how much of it is due by the cutoff time (COT).
# Both are in the activity type's unit (km or hours). A target_cot of 0 means nothing is due by the COT.
# Goals saved before COT existed have no target_cot.
# Goals can be set and changed only on Mondays. CheckGoalsJob fills in cot_reached and total_reached
# after each cutoff; they are final, and nil means not checked.
class Goal < ApplicationRecord
  MAX_TARGET = { "km" => 1_000, "h" => 7 * 24 }.freeze

  belongs_to :user
  belongs_to :activity_type

  delegate :unit, :distance?, to: :activity_type, allow_nil: true

  scope :checked, -> { where.not(cot_reached: nil).or(where.not(total_reached: nil)) }
  scope :missed, -> { where(cot_reached: false).or(where(total_reached: false)) }
  scope :for_period, ->(period) { where(starts_on: period.begin, ends_on: period.end).includes(:activity_type) }

  validates :activity_type_id, uniqueness: { scope: %i[ user_id starts_on ends_on ], message: "already has a goal this week" }
  validates :starts_on, presence: true
  validates :ends_on, comparison: { greater_than_or_equal_to: :starts_on }, if: :starts_on
  validates :target, numericality: { greater_than: 0, less_than_or_equal_to: ->(goal) { MAX_TARGET.fetch(goal.unit, 1_000) } }
  validates :target_cot, numericality: { greater_than_or_equal_to: 0 }
  validate :target_cot_within_target

  # This week, Monday to Sunday, in the app's time zone.
  def self.current_period
    Time.zone.today.all_week(:monday)
  end

  # The cutoff time: the end of the period's Thursday, in the app's time zone.
  def self.cot(period = current_period)
    (period.begin + 3).in_time_zone.end_of_day
  end

  # The last moment that counts toward the COT ("cot") or the Total ("total").
  def self.cutoff(type, period)
    case type
    when "cot" then cot(period)
    when "total" then period.end.in_time_zone.end_of_day
    else raise ArgumentError, "Unknown cutoff: #{type.inspect}"
    end
  end

  def self.setting_open?
    Time.zone.today.monday?
  end

  def target=(value)
    super(decimal_point(value))
  end

  def target_cot=(value)
    super(decimal_point(value))
  end

  def changeable?
    self.class.setting_open? && period == self.class.current_period
  end

  def period
    starts_on..ends_on
  end

  # In meters or seconds, to compare with WeeklySummary's totals.
  def target_amount
    base_amount(target)
  end

  def target_cot_amount
    base_amount(target_cot) if target_cot
  end

  # What counts right now: the COT until the cutoff, then the Total.
  # Always the Total for a goal with nothing due by the COT.
  def due_amount
    due_by_cot? && !cot_passed? ? target_cot_amount : target_amount
  end

  # False for a COT of 0, and for a goal without one.
  def due_by_cot?
    target_cot.present? && target_cot.positive?
  end

  # Until the cutoff, for a COT of 0.
  def nothing_due_yet?
    target_cot == 0 && !cot_passed?
  end

  def cot_passed?
    Time.current > self.class.cot(period)
  end

  private
    # Vietnamese decimals use a comma: "1,5" is 1.5.
    def decimal_point(value)
      value.is_a?(String) ? value.strip.tr(",", ".") : value
    end

    def base_amount(number)
      number * (distance? ? 1_000 : 3_600)
    end

    def target_cot_within_target
      return if errors.include?(:target) || errors.include?(:target_cot)

      errors.add(:target_cot, "can't be more than Total") if target_cot > target
    end
end
