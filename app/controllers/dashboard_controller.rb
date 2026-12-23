class DashboardController < ApplicationController
  rate_limit to: 5, within: 1.minute, only: :refresh, with: -> { redirect_to dashboard_path, alert: "Try again in a minute." }

  before_action :set_strava_connection

  def show
    return unless @strava

    @summary = WeeklySummary.new(@strava)
    goals = Current.user.goals.for_period(@summary.week_start.to_date.all_week(:monday))
    @lines = GoalProgress.lines(@summary.rows, goals)
  rescue StravaApi::Unauthorized
    @strava.destroy!
    redirect_to connect_path, alert: "Strava access was removed. Connect Strava again."
  rescue StravaApi::Error => e
    Rails.logger.warn(e.message)
    @strava_unavailable = true
  end

  # Drops the cached week so the dashboard fetches it from Strava again.
  def refresh
    WeeklySummary.new(@strava).expire if @strava
    redirect_to dashboard_path, status: :see_other
  end

  private
    def set_strava_connection
      @strava = Current.user.connections.find_by(provider: "strava")
    end
end
