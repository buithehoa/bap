# Connecting an activity service to the signed-in user. Strava's OAuth callback
# lands on #create; its failures go through SessionsController#failure.
class ConnectionsController < ApplicationController
  REQUIRED_SCOPE = "activity:read_all"

  allow_unconnected_access
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to connect_path, alert: "Try again later." }

  def self.failure_alert(message)
    message == "access_denied" ? "Bap needs a Strava connection to work." : "Strava connection didn't complete. Try again."
  end

  def index
    redirect_to dashboard_path if !connections_required? || Current.user.connected?
  end

  def create
    auth = request.env["omniauth.auth"]

    if auth.blank? || auth.provider != "strava"
      redirect_to connect_path, alert: self.class.failure_alert(nil)
    elsif auth.extra.granted_scopes.exclude?(REQUIRED_SCOPE)
      redirect_to connect_path, alert: "Please allow Bap to view all your activities, including private ones."
    elsif connected_to_another_user?(auth)
      already_connected
    else
      connect(auth)
      redirect_to after_connection_url
    end
  rescue ActiveRecord::RecordNotUnique
    already_connected
  end

  # Revokes Bap's access on Strava, then forgets the connection. The connection
  # goes even if Strava can't be reached, and the user is told to revoke it there.
  def destroy
    connection = Current.user.connections.find_by!(provider: params[:provider])
    revoked = StravaApi.revoke(connection.refresh_token)
    connection.destroy!

    if revoked
      redirect_to connect_path, notice: "Disconnected from Strava.", status: :see_other
    else
      redirect_to connect_path, status: :see_other,
        alert: "Disconnected in Bap, but Strava didn't confirm. Remove Bap under Strava's Settings → My Apps."
    end
  end

  private
    def connected_to_another_user?(auth)
      Connection.where(provider: auth.provider, uid: auth.uid).where.not(user: Current.user).exists?
    end

    # The new tokens are dropped, not revoked: revoking would cut off the other account too.
    def already_connected
      redirect_to connect_path, alert: "This Strava account is already connected to another Bap account."
    end

    def connect(auth)
      Current.user.connections.find_or_initialize_by(provider: auth.provider).update!(
        uid: auth.uid,
        access_token: auth.credentials.token,
        refresh_token: auth.credentials.refresh_token,
        expires_at: Time.at(auth.credentials.expires_at),
        scope: auth.extra.granted_scopes.join(",")
      )
    end
end
