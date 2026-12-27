# Turns a week's saved Strava totals into one row per activity type. Activity types are
# applied here, not when saving, so renaming or regrouping one shows at once.
class WeeklySummary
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

  # Swim, Ride, Run first, then the rest by name.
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
end
