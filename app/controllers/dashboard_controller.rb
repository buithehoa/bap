# Every member ranked by this week's progress, with the signed-in user at the top.
class DashboardController < ApplicationController
  include OwnTotals

  def show
    update_own_totals
    @you, @others = Ranking.new(Participant.this_week).entries.partition { |entry| entry.participant.user == Current.user }
  end
end
