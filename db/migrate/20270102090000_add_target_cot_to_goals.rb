# The part of a goal's target due by the cutoff time (COT). Goals saved before this have none.
class AddTargetCotToGoals < ActiveRecord::Migration[8.1]
  def change
    add_column :goals, :target_cot, :decimal, precision: 6, scale: 2
  end
end
