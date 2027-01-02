# A Strava connection's totals for one week, one entry per Strava type. Bap keeps this
# week and last week, never the activities themselves. No row means not fetched yet;
# an empty list means no activities.
class WeeklyTotal < ApplicationRecord
  FRESH_FOR = 10.minutes
  # Strava wants deleted activities gone within 48 hours, so older copies aren't used or kept.
  KEEP_FOR = 48.hours

  belongs_to :connection

  scope :current, -> { where(week_starts_on: this_week, fetched_at: KEEP_FOR.ago..) }

  def self.this_week(now = Time.current)
    now.to_date.beginning_of_week(:monday)
  end

  # Asks Strava for everything since last Monday and overwrites both weeks.
  # Raises StravaApi::Error (nothing saved) if Strava fails.
  def self.refresh!(connection, now: Time.current)
    weeks = [ this_week(now), this_week(now) - 7 ]
    activities = StravaApi.activities(connection.access_token!, after: weeks.last.in_time_zone - 1, before: now)
      .group_by { |activity| week_of(activity) }

    upsert_all(
      weeks.map { |week| { connection_id: connection.id, week_starts_on: week, totals: sum_by_type(activities.fetch(week, [])), fetched_at: now } },
      unique_by: %i[ connection_id week_starts_on ]
    )
    nil
  end

  def self.refresh_if_stale!(connection, now: Time.current)
    fresh = where(connection: connection, week_starts_on: this_week(now), fetched_at: (now - FRESH_FOR)..).exists?
    refresh!(connection, now: now) unless fresh
  end

  def self.delete_outdated
    where(week_starts_on: ...(this_week - 7)).or(where(fetched_at: ...KEEP_FOR.ago)).delete_all
  end

  # nil for an activity without a usable start time.
  def self.week_of(activity)
    started = Time.zone.parse(activity["start_date"].to_s)
    this_week(started) if started
  end

  # One entry per Strava type, as saved in totals.
  def self.sum_by_type(activities)
    activities.group_by { |a| (a["sport_type"].presence || a["type"]).to_s }.map do |type, group|
      { "type" => type, "distance_m" => group.sum { |a| a["distance"].to_f }, "moving_time_s" => group.sum { |a| a["moving_time"].to_i } }
    end
  end

  private_class_method :week_of
end
