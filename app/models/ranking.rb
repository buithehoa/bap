# Orders participants by progress toward what is due next (see Participant), highest first,
# then by the whole week's progress, then by name.
# Members without progress come last: first those waiting for totals,
# then those without goals.
class Ranking
  def initialize(participants)
    @participants = participants
  end

  def participants
    with_progress, without = @participants.partition(&:due_progress)

    with_progress.sort_by { |participant| [ -participant.due_progress, -participant.progress, *participant.user.name_sort_key ] } +
      without.sort_by { |participant| [ participant.goals.empty? ? 1 : 0, *participant.user.name_sort_key ] }
  end
end
