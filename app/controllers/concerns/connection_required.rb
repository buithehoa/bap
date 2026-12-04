# Bap needs an activity service to work: a signed-in user who hasn't connected
# Strava (or, later, Garmin) is kept on the connect page. Include it after
# Authentication. Signed-out visitors pass through, so public pages stay public.
module ConnectionRequired
  extend ActiveSupport::Concern

  included do
    before_action :require_connection
  end

  class_methods do
    def allow_unconnected_access(**options)
      skip_before_action :require_connection, **options
    end
  end

  private
    def require_connection
      return unless connections_required? && authenticated? && !Current.user.connected?

      session[:return_to_after_connecting] = request.url if request.get? || request.head?
      redirect_to connect_path
    end

    # Off until Strava is configured, so nobody is stuck on a button that can't work.
    def connections_required?
      Rails.configuration.x.strava_enabled
    end

    def after_connection_url
      session.delete(:return_to_after_connecting) || dashboard_url
    end
end
