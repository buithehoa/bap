# Orders participants by progress, highest first. Equal progress shares a rank (1, 1, 3).
# Members without progress come last, unranked: first those waiting for totals,
# then those without goals.
class Ranking
  Entry = Data.define(:participant, :rank)

  def initialize(participants)
    @participants = participants
  end

  def entries
    ranked, unranked = @participants.partition(&:progress)
    ranked = ranked.sort_by { |participant| [ -participant.progress, *name_key(participant) ] }
    unranked = unranked.sort_by { |participant| [ participant.goals.empty? ? 1 : 0, *name_key(participant) ] }

    ranked.map { |participant| Entry.new(participant, 1 + ranked.count { |other| other.progress > participant.progress }) } +
      unranked.map { |participant| Entry.new(participant, nil) }
  end

  private
    # By name whatever its case; nameless members after the named ones.
    def name_key(participant)
      name = participant.user.public_name.to_s.downcase
      [ name.empty? ? 1 : 0, name, participant.user.id ]
    end
end
