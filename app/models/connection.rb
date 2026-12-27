# A user's link to an activity service (Strava now, Garmin later), holding the
# OAuth tokens Bap uses to read their activities.
class Connection < ApplicationRecord
  PROVIDERS = %w[ strava ].freeze

  belongs_to :user
  has_many :weekly_totals, dependent: :delete_all

  encrypts :access_token, :refresh_token

  validates :provider, inclusion: { in: PROVIDERS }, uniqueness: { scope: :user_id }
  validates :uid, presence: true, uniqueness: { scope: :provider }
  validates :access_token, :refresh_token, :expires_at, presence: true

  # An access token good for at least 5 more minutes, refreshing it first if needed.
  # Raises StravaApi::Unauthorized when the athlete has revoked Bap.
  def access_token!
    return access_token if expires_at > 5.minutes.from_now

    tokens = StravaApi.refresh(refresh_token)
    update!(access_token: tokens.fetch("access_token"), refresh_token: tokens.fetch("refresh_token"),
            expires_at: Time.zone.at(tokens.fetch("expires_at")))
    access_token
  rescue StravaApi::Unauthorized
    # Another request may have rotated the refresh token first, which kills the one we sent.
    sent = refresh_token
    reload
    raise if refresh_token == sent
    access_token!
  end
end
