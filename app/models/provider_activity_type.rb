# What a provider calls an activity type: Strava's "TrailRun" counts toward Run.
class ProviderActivityType < ApplicationRecord
  belongs_to :activity_type

  validates :provider, inclusion: { in: Connection::PROVIDERS }
  validates :provider_type, presence: true, uniqueness: { scope: :provider }

  # { "TrailRun" => #<ActivityType Run>, ... }
  def self.lookup(provider)
    where(provider: provider).includes(:activity_type).to_h { |type| [ type.provider_type, type.activity_type ] }
  end
end
