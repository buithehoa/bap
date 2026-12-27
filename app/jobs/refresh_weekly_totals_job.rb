# Updates every member's saved totals, so the ranking is fair to those who haven't
# visited and activities deleted on Strava disappear here too. One member's failure
# doesn't stop the rest.
class RefreshWeeklyTotalsJob < ApplicationJob
  def perform
    Connection.where(provider: "strava").find_each { |connection| refresh(connection) }
    WeeklyTotal.delete_outdated
  end

  private
    def refresh(connection)
      WeeklyTotal.refresh!(connection)
    rescue StravaApi::Unauthorized
      connection.destroy!
    rescue StandardError => e
      Rails.logger.error("Weekly totals not refreshed for connection #{connection.id}: #{e.class}: #{e.message}")
    end
end
