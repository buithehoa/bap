# A user's link to an activity service (Strava now, Garmin later), holding the
# OAuth tokens Bap uses to read their activities.
class Connection < ApplicationRecord
  PROVIDERS = %w[ strava ].freeze

  belongs_to :user

  encrypts :access_token, :refresh_token

  validates :provider, inclusion: { in: PROVIDERS }, uniqueness: { scope: :user_id }
  validates :uid, presence: true, uniqueness: { scope: :provider }
  validates :access_token, :refresh_token, :expires_at, presence: true
end
