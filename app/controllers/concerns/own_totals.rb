# Keeps the signed-in user's saved Strava totals up to date on the pages that show them.
# If they removed Bap on Strava, the connection goes and they are asked to connect again.
module OwnTotals
  extend ActiveSupport::Concern

  STRAVA_UNAVAILABLE = "Couldn't reach Strava. Try again in a few minutes."

  included do
    rescue_from StravaApi::Unauthorized, with: :strava_access_removed
  end

  private
    def strava_connection
      @strava_connection ||= Current.user.connections.find_by(provider: "strava")
    end

    # The saved totals still show when Strava can't be reached.
    def update_own_totals
      WeeklyTotal.refresh_if_stale!(strava_connection) if strava_connection
    rescue StravaApi::Unauthorized
      raise
    rescue StravaApi::Error => e
      Rails.logger.warn(e.message)
      @strava_unavailable = true
    end

    def strava_access_removed
      strava_connection.destroy!
      redirect_to connect_path, alert: "Strava access was removed. Connect Strava again."
    end
end
