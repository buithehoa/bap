# The signed-in athlete's activities this week (Monday 00:00 until now, in the
# app's time zone), totalled per activity type. Cached for 10 minutes.
class WeeklySummary
  CACHE_FOR = 10.minutes

  # Strava types without an ActivityType get their own row. These show distance...
  DISTANCE_TYPES = %w[
    Walk Hike Rowing VirtualRow AlpineSki BackcountrySki NordicSki RollerSki Snowshoe Canoeing Kayaking
    StandUpPaddling InlineSkate IceSkate Skateboard Wheelchair Sail Kitesurf Windsurf
  ].freeze
  # ...and these show moving time.
  TIME_TYPES = %w[
    Badminton Basketball Cricket Crossfit Dance Elliptical Golf HighIntensityIntervalTraining
    Padel PhysicalTherapy Pickleball Pilates Racquetball RockClimbing Snowboard Soccer Squash
    StairStepper Surfing TableTennis Tennis Volleyball Workout
  ].freeze

  # activity_type is nil for a Strava type Bap has no ActivityType for.
  Row = Data.define(:name, :distance_m, :moving_time_s, :show_distance, :activity_type) do
    alias_method :show_distance?, :show_distance

    def self.not_started(activity_type)
      new(name: activity_type.name, distance_m: 0, moving_time_s: 0, show_distance: activity_type.distance?, activity_type: activity_type)
    end

    def sort_key
      activity_type ? activity_type.sort_key : [ ActivityType::LEADING.size, name ]
    end
  end

  # Saved totals as rows: Swim, Ride, Run first, then the rest by name.
  # activity_types is ProviderActivityType.lookup("strava").
  def self.rows(totals, activity_types)
    totals
      .group_by { |total| activity_types[total["type"]] || total["type"] }
      .map { |key, group| build_row(key, group) }
      .sort_by(&:sort_key)
  end

  # key is an ActivityType, or Strava's own type name.
  def self.build_row(key, totals)
    activity_type = key if key.is_a?(ActivityType)
    distance = totals.sum { |total| total["distance_m"] }
    Row.new(name: activity_type&.name || key.underscore.titleize.presence || "Other",
            distance_m: distance, moving_time_s: totals.sum { |total| total["moving_time_s"] },
            show_distance: activity_type ? activity_type.distance? : show_distance?(key, distance),
            activity_type: activity_type)
  end

  def self.show_distance?(strava_type, distance)
    return true if DISTANCE_TYPES.include?(strava_type)
    return false if TIME_TYPES.include?(strava_type)
    distance.positive? # a type Strava added after this list
  end

  private_class_method :build_row, :show_distance?

  attr_reader :connection, :week_start, :now

  def initialize(connection, now: Time.current)
    @connection = connection
    @now = now
    @week_start = now.beginning_of_week(:monday)
  end

  # Swim, Ride, Run first, then the rest by name. Raises StravaApi::Error (nothing cached) if Strava fails.
  def rows
    totals = Rails.cache.fetch(cache_key, expires_in: CACHE_FOR) { strava_totals }
    self.class.rows(totals.map(&:stringify_keys), ProviderActivityType.lookup("strava"))
  end

  def expire
    Rails.cache.delete(cache_key)
  end

  private
    # Keyed on the connection, so reconnecting another athlete never shows the old week.
    def cache_key
      [ "weekly_strava_totals", connection.id, week_start.to_date.iso8601 ]
    end

    # One plain hash per Strava type. Activity types are applied after the cache,
    # so renaming or regrouping one shows at once.
    def strava_totals
      StravaApi.activities(connection.access_token!, after: week_start - 1, before: now)
        .select { |a| started_this_week?(a) }
        .group_by { |a| (a["sport_type"].presence || a["type"]).to_s }
        .map do |type, group|
          { type: type, distance_m: group.sum { |a| a["distance"].to_f }, moving_time_s: group.sum { |a| a["moving_time"].to_i } }
        end
    end

    # Strava filters on start time already; this guards the week's first second.
    def started_this_week?(activity)
      started = Time.zone.parse(activity["start_date"].to_s)
      started.present? && started >= week_start
    end
end
