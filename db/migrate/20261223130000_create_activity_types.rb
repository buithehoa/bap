# Goals stored the activity's name as text. They now point at an activity_types
# row, and provider_activity_types says which Strava types count toward each.
# New databases load the schema instead and get these rows from db/seeds.rb.
class CreateActivityTypes < ActiveRecord::Migration[8.1]
  TYPES = [
    [ "run", "Run", "km", %w[ Run TrailRun VirtualRun ] ],
    [ "ride", "Ride", "km", %w[ Ride MountainBikeRide GravelRide EBikeRide EMountainBikeRide VirtualRide Velomobile Handcycle ] ],
    [ "swim", "Swim", "km", %w[ Swim ] ],
    [ "strength", "Strength", "h", %w[ WeightTraining ] ],
    [ "yoga", "Yoga", "h", %w[ Yoga ] ]
  ].freeze

  def up
    create_table :activity_types do |t|
      t.string :code, null: false, index: { unique: true }
      t.string :name, null: false, index: { unique: true }
      t.string :unit, null: false
      t.timestamps
    end

    create_table :provider_activity_types do |t|
      t.references :activity_type, null: false, foreign_key: true
      t.string :provider, null: false
      t.string :provider_type, null: false
      t.timestamps
    end
    # A provider's type counts toward one activity type only.
    add_index :provider_activity_types, [ :provider, :provider_type ], unique: true

    TYPES.each do |code, name, unit, strava_types|
      execute "INSERT INTO activity_types (code, name, unit, created_at, updated_at) " \
              "VALUES ('#{code}', '#{name}', '#{unit}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)"
      strava_types.each do |type|
        execute "INSERT INTO provider_activity_types (activity_type_id, provider, provider_type, created_at, updated_at) " \
                "SELECT id, 'strava', '#{type}', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM activity_types WHERE code = '#{code}'"
      end
    end

    add_reference :goals, :activity_type, foreign_key: true
    execute "UPDATE goals SET activity_type_id = (SELECT id FROM activity_types WHERE name = goals.activity)"
    change_column_null :goals, :activity_type_id, false
    remove_index :goals, [ :user_id, :starts_on, :ends_on, :activity ]
    remove_column :goals, :activity
    add_index :goals, [ :user_id, :starts_on, :ends_on, :activity_type_id ], unique: true, name: "index_goals_on_user_period_and_activity_type"
  end

  def down
    add_column :goals, :activity, :string
    execute "UPDATE goals SET activity = (SELECT name FROM activity_types WHERE id = goals.activity_type_id)"
    change_column_null :goals, :activity, false
    remove_index :goals, name: "index_goals_on_user_period_and_activity_type"
    remove_reference :goals, :activity_type, foreign_key: true
    add_index :goals, [ :user_id, :starts_on, :ends_on, :activity ], unique: true
    drop_table :provider_activity_types
    drop_table :activity_types
  end
end
