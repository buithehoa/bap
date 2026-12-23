class CreateGoals < ActiveRecord::Migration[8.1]
  def change
    create_table :goals do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.string :activity, null: false
      t.decimal :target, precision: 6, scale: 2, null: false
      t.timestamps
    end
    # One target per activity in a period.
    add_index :goals, [ :user_id, :starts_on, :ends_on, :activity ], unique: true
  end
end
