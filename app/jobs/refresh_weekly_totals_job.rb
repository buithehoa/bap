# Updates every member's saved totals, so the ranking is fair to those who haven't
# visited and activities deleted on Strava disappear here too. One member's failure
# doesn't stop the rest. At Strava's request limit it stops and continues later.
class RefreshWeeklyTotalsJob < ApplicationJob
  LIMIT_RESETS_IN = 15.minutes

  # Everyone, or only connection_ids when continuing after the limit.
  def perform(connection_ids = nil)
    connections = Connection.where(provider: "strava")
    connections = connections.where(id: connection_ids) if connection_ids

    connections.find_each do |connection|
      refresh(connection)
    rescue StravaApi::RateLimited
      self.class.set(wait: LIMIT_RESETS_IN).perform_later(connections.where(id: connection.id..).order(:id).ids)
      break
    end
    WeeklyTotal.delete_outdated
  end

  private
    def refresh(connection)
      refresh_or_disconnect(connection)
    rescue StravaApi::RateLimited
      raise
    rescue StandardError => e
      Rails.logger.error("Weekly totals not refreshed for connection #{connection.id}: #{e.class}: #{e.message}")
    end

    # A member who removed Bap on Strava loses the connection, as when they visit.
    def refresh_or_disconnect(connection)
      WeeklyTotal.refresh!(connection)
    rescue StravaApi::Unauthorized
      connection.destroy!
    end
end
