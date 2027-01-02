class User < ApplicationRecord
  PROVIDER_NAMES = { "google_oauth2" => "Google", "facebook" => "Facebook" }.freeze
  PROVIDERS = PROVIDER_NAMES.keys

  has_many :sessions, dependent: :destroy
  has_many :connections, dependent: :destroy
  has_many :goals, dependent: :destroy

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :provider, inclusion: { in: PROVIDERS }
  validates :uid, presence: true, uniqueness: { scope: :provider }

  # Whether the user has connected an activity service (Strava, later Garmin).
  def connected?
    connections.exists?
  end

  def provider_name
    PROVIDER_NAMES.fetch(provider)
  end

  # The name other members may see: nil when it is missing or is really an email address.
  def public_name
    name.presence unless name.to_s.strip.match?(URI::MailTo::EMAIL_REGEXP)
  end

  # For lists of members: by name whatever its case, nameless members after the named ones.
  def name_sort_key
    name = public_name.to_s.downcase
    [ name.empty? ? 1 : 0, name, id ]
  end

  # Finds the user by the provider's stable account id, or creates one, and
  # overwrites the profile with what the provider reports now (including nil).
  def self.from_omniauth!(auth)
    find_or_initialize_by(provider: auth.provider, uid: auth.uid).tap do |user|
      # [:name] because OmniAuth's info.name falls back to the email.
      user.update!(name: auth.info[:name], email_address: auth.info.email, image_url: auth.info.image)
    end
  end
end
