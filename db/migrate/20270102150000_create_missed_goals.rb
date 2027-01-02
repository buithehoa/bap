# One row per goal a member missed at a cutoff. deadline_type is "cot" or "total", and target is
# the number that was missed, copied because goals can be edited or deleted afterwards.
class CreateMissedGoals < ActiveRecord::Migration[8.1]
  def change
    create_table :missed_goals do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :activity_type, null: false, foreign_key: true
      t.date :week_starts_on, null: false
      t.string :deadline_type, null: false
      t.decimal :target, precision: 6, scale: 2, null: false
      t.timestamps
    end
    add_index :missed_goals, [ :user_id, :week_starts_on, :activity_type_id, :deadline_type ], unique: true,
      name: "index_missed_goals_on_user_week_activity_type_and_deadline"
  end
end
