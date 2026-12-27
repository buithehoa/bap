# Queues one refresh when weekly totals first reach production, so members don't
# show "Not updated yet" until the daily job runs. It starts once the app is up.
class FillWeeklyTotals < ActiveRecord::Migration[8.1]
  def up
    RefreshWeeklyTotalsJob.perform_later if Rails.env.production?
  end

  def down
  end
end
