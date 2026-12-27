# One member's week. Everyone sees the saved totals; only your own page updates them from Strava.
class ParticipantsController < ApplicationController
  include OwnTotals

  rate_limit to: 5, within: 1.minute, only: :refresh, with: -> { redirect_to participant_path(Current.user), alert: "Try again in a minute." }

  def show
    user_id = params[:id].to_i
    @own = user_id == Current.user.id
    update_own_totals if @own
    @participant = Participant.find(user_id)
  end

  # Asks Strava for your totals again, however recent the saved ones are.
  def refresh
    WeeklyTotal.refresh!(strava_connection) if strava_connection
    redirect_to participant_path(Current.user), status: :see_other
  rescue StravaApi::Unauthorized
    raise
  rescue StravaApi::Error => e
    Rails.logger.warn(e.message)
    redirect_to participant_path(Current.user), alert: STRAVA_UNAVAILABLE, status: :see_other
  end
end
