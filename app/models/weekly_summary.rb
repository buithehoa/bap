# The signed-in athlete's activities this week (Monday 00:00 until now, in the
# app's time zone), totalled per activity group. Cached for 10 minutes.
class WeeklySummary
  CACHE_FOR = 10.minutes

  # Related Strava sport types share one row. Any other type gets its own row.
  GROUPS = {
    "Run" => %w[ Run TrailRun VirtualRun ],
    "Ride" => %w[ Ride MountainBikeRide GravelRide EBikeRide EMountainBikeRide VirtualRide Velomobile Handcycle ],
    "Swim" => %w[ Swim ],
    "Walk" => %w[ Walk ],
    "Hike" => %w[ Hike ],
    "Row" => %w[ Rowing VirtualRow ],
    "Strength" => %w[ WeightTraining ]
  }.freeze
  # These rows always come first, in this order; the rest follow by name.
  LEADING = %w[ Swim Ride Run ].freeze

  GROUP_OF = GROUPS.flat_map { |group, types| types.map { |type| [ type, group ] } }.to_h.freeze

  # Shown as distance; every other known type is shown as moving time.
  DISTANCE_GROUPS = (GROUPS.keys - %w[ Strength ] + %w[
    AlpineSki BackcountrySki NordicSki RollerSki Snowshoe Canoeing Kayaking StandUpPaddling
    InlineSkate IceSkate Skateboard Wheelchair Sail Kitesurf Windsurf
  ]).freeze
  # Strava's SportType enum, minus the distance ones above.
  TIME_TYPES = %w[
    Badminton Basketball Cricket Crossfit Dance Elliptical Golf HighIntensityIntervalTraining
    Padel PhysicalTherapy Pickleball Pilates Racquetball RockClimbing Snowboard Soccer Squash
    StairStepper Surfing TableTennis Tennis Volleyball WeightTraining Workout Yoga
  ].freeze

  Row = Data.define(:name, :distance_m, :moving_time_s, :show_distance) do
    alias_method :show_distance?, :show_distance
  end

  # Swim, Ride, Run first, then the rest by name.
  def self.sort_key(name)
    [ LEADING.index(name) || LEADING.size, name ]
  end

  attr_reader :connection, :week_start, :now

  def initialize(connection, now: Time.current)
    @connection = connection
    @now = now
    @week_start = now.beginning_of_week(:monday)
  end

  # Swim, Ride, Run first, then the rest by name. Raises StravaApi::Error (nothing cached) if Strava fails.
  def rows
    Rails.cache.fetch(cache_key, expires_in: CACHE_FOR) { totals }.map { |attrs| Row.new(**attrs) }
  end

  def expire
    Rails.cache.delete(cache_key)
  end

  private
    # Keyed on the connection, so reconnecting another athlete never shows the old week.
    def cache_key
      [ "weekly_summary", connection.id, week_start.to_date.iso8601 ]
    end

    # Plain hashes, so the cache holds no app classes.
    def totals
      activities = StravaApi.activities(connection.access_token!, after: week_start - 1, before: now)
      activities
        .select { |a| started_this_week?(a) }
        .group_by { |a| group_name(a) }
        .map { |name, group| total(name, group) }
        .sort_by { |row| self.class.sort_key(row[:name]) }
    end

    # Strava filters on start time already; this guards the week's first second.
    def started_this_week?(activity)
      started = Time.zone.parse(activity["start_date"].to_s)
      started.present? && started >= week_start
    end

    def total(name, activities)
      distance = activities.sum { |a| a["distance"].to_f }
      { name: name, distance_m: distance, moving_time_s: activities.sum { |a| a["moving_time"].to_i },
        show_distance: show_distance?(name, activities, distance) }
    end

    def group_name(activity)
      type = (activity["sport_type"].presence || activity["type"]).to_s
      GROUP_OF.fetch(type) { type.underscore.titleize.presence || "Other" }
    end

    def show_distance?(name, activities, distance)
      type = activities.first["sport_type"].presence || activities.first["type"]
      return true if DISTANCE_GROUPS.include?(name) || DISTANCE_GROUPS.include?(type)
      return false if TIME_TYPES.include?(type)
      distance.positive? # a type Strava added after this list
    end
end
