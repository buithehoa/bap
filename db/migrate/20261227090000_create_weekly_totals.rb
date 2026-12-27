# Each Strava connection's totals for one week. totals is a list with one entry per
# Strava type: { "type", "distance_m", "moving_time_s" }. Empty means no activities.
class CreateWeeklyTotals < ActiveRecord::Migration[8.1]
  def change
    create_table :weekly_totals do |t|
      t.references :connection, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.date :week_starts_on, null: false
      t.json :totals, null: false
      t.datetime :fetched_at, null: false
      t.timestamps
    end
    add_index :weekly_totals, [ :connection_id, :week_starts_on ], unique: true
  end
end
