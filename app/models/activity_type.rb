# A kind of activity Bap supports goals for, such as Run (km) or Strength (hours).
# The name can change freely; code is the fixed handle for code and seeds.
class ActivityType < ApplicationRecord
  UNITS = %w[ km h ].freeze
  # These come first, in this order; the rest follow by name.
  LEADING = %w[ swim ride run ].freeze

  has_many :provider_activity_types, dependent: :destroy
  has_many :goals, dependent: :restrict_with_exception
  has_many :missed_goals, dependent: :restrict_with_exception

  validates :code, :name, presence: true, uniqueness: true
  validates :unit, inclusion: { in: UNITS }

  def self.in_order
    all.sort_by(&:sort_key)
  end

  def sort_key
    [ LEADING.index(code) || LEADING.size, name ]
  end

  def distance?
    unit == "km"
  end
end
