# Whether the goal was reached by the COT and by the end of the week. Empty means not checked.
# The index finds a week's goals, and the weeks with results, without reading every goal.
class AddResultsToGoals < ActiveRecord::Migration[8.1]
  def change
    add_column :goals, :cot_reached, :boolean
    add_column :goals, :total_reached, :boolean
    add_index :goals, :starts_on
  end
end
