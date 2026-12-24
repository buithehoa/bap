class SettingsController < ApplicationController
  def show
    @strava_connected = Current.user.connections.exists?(provider: "strava")
  end
end
