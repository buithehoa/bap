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

    with_progress.sort_by { |participant| [ -participant.due_progress, -participant.progress, *name_key(participant) ] } +
      without.sort_by { |participant| [ participant.goals.empty? ? 1 : 0, *name_key(participant) ] }
  end

  private
    # By name whatever its case; nameless members after the named ones.
    def name_key(participant)
      name = participant.user.public_name.to_s.downcase
      [ name.empty? ? 1 : 0, name, participant.user.id ]
    end
end
