module ApplicationHelper
  # "Signed in as one@example.com", or "Signed in with Facebook" without an email.
  def signed_in_as(user)
    user.email_address.present? ? "Signed in as #{user.email_address}" : "Signed in with #{user.provider_name}"
  end

  # The user's name, or their email without one. Facebook may send neither.
  def account_name(user)
    user.name.presence || user.email_address.presence || signed_in_as(user)
  end

  # A member's name as the current user sees it. Never shows another member's email.
  def participant_name(user)
    user == Current.user ? account_name(user) : user.public_name || "Bap member"
  end

  # 12345.6 meters → "12.3 km"
  def format_distance(meters)
    "#{number_with_precision(meters / 1000.0, precision: 1)} km"
  end

  # 5400 seconds → "1h 30m"; under an hour → "45m"
  def format_duration(seconds)
    hours, minutes = (seconds.to_i / 60).divmod(60)
    hours.zero? ? "#{minutes}m" : "#{hours}h #{minutes.to_s.rjust(2, "0")}m"
  end

  # Dates → "Mon 21 Dec – Sun 27 Dec"
  def format_period(period)
    [ period.begin, period.end ].map { |date| date.strftime("%a %-d %b") }.join(" – ")
  end

  # 15.0 → "15", 1.5 → "1.5"
  def goal_number(number)
    number_with_precision(number, precision: 2, strip_insignificant_zeros: true)
  end

  # The goal's Total, or another amount in its unit: "15 km", "1.5 h"
  def format_target(goal, amount = goal.target)
    "#{goal_number(amount)} #{goal.unit}"
  end

  # "Run (km)", "Yoga (hours)"
  def activity_type_label(activity_type)
    "#{activity_type.name} (#{activity_type.distance? ? "km" : "hours"})"
  end

  # A member page line: "9.2 / 15 km", "1h 30m / 4 h", or just the total without a goal.
  def format_progress(line)
    return line.row.show_distance? ? format_distance(line.amount) : format_duration(line.amount) unless line.goal

    "#{format_done(line, line.reached?)} / #{format_target(line.goal)}"
  end

  # Progress toward the COT: "3 / 5 km", "1h 30m / 2 h", and "5 km ✓" once it is reached.
  def format_cot_progress(line)
    target = format_target(line.goal, line.goal.target_cot)
    line.cot_reached? ? "#{target} ✓" : "#{format_done(line, false)} / #{target}"
  end

  # The amount done on a goal. Distances round down until the target is reached,
  # so 9.99 of 10 km doesn't read "10 / 10 km".
  def format_done(line, reached)
    return format_duration(line.amount) unless line.goal.distance?

    number_with_precision(line.amount / 1000.0, precision: 1, strip_insignificant_zeros: true, round_mode: reached ? :default : :down)
  end

  # A goal's result at a cutoff: green check, red cross, or a grey dash when it wasn't checked.
  def goal_result(reached)
    label, css, name = { true => [ "Reached", "text-green-600", "check-circle" ], false => [ "Missed", "text-red-600", "x-circle" ],
                         nil => [ "Not checked", "text-gray-400" ] }.fetch(reached)
    mark = name ? icon(name, class: "size-6", aria: { hidden: true }) : tag.span("–", aria: { hidden: true })
    tag.span safe_join([ mark, tag.span(label, class: "sr-only") ]), class: "relative flex h-6 items-center justify-center #{css}"
  end

  # Five corns, the ones past count greyed out.
  def corns(count)
    tag.span role: "img", aria: { label: "#{count} of #{Participant::CORNS} corns" }, class: "whitespace-nowrap" do
      safe_join(Array.new(Participant::CORNS) { |i| tag.span("🌽", class: ("grayscale opacity-30" if i >= count)) })
    end
  end

  # Facebook Login is offered only when FACEBOOK_APP_ID is set (see config/initializers/omniauth.rb).
  def facebook_sign_in_enabled?
    Rails.configuration.x.sign_in_providers.include?("facebook")
  end
end
