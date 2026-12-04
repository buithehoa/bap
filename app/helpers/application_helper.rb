module ApplicationHelper
  # 12345.6 meters → "12.3 km"
  def format_distance(meters)
    "#{number_with_precision(meters / 1000.0, precision: 1)} km"
  end

  # 5400 seconds → "1h 30m"; under an hour → "45m"
  def format_duration(seconds)
    hours, minutes = (seconds.to_i / 60).divmod(60)
    hours.zero? ? "#{minutes}m" : "#{hours}h #{minutes.to_s.rjust(2, "0")}m"
  end

  # Facebook Login is offered only when FACEBOOK_APP_ID is set (see config/initializers/omniauth.rb).
  def facebook_sign_in_enabled?
    Rails.configuration.x.sign_in_providers.include?("facebook")
  end
end
