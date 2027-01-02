# Every member, sorted by progress (see Ranking).
class DashboardController < ApplicationController
  include OwnTotals

  def show
    update_own_totals
    @participants = Ranking.new(Participant.this_week).participants
  end
end
