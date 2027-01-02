require "test_helper"

class RankingTest < ActiveSupport::TestCase
  Person = Struct.new(:user, :goals, :progress)

  test "highest progress first, ties go by name" do
    people = [ person("D", 1/4r), person("B", 1/2r), person("C", 1r), person("A", 1/2r) ]
    assert_equal %w[C A B D], ranked(*people)
  end

  test "sorts on exact progress, not the rounded percentage" do
    assert_equal %w[B A], ranked(person("A", 0.641r), person("B", 0.649r))
  end

  test "members waiting for totals, then members without goals, come last" do
    people = [ person("E", nil, goals: []), person("F", nil), person("D", 0r) ]
    assert_equal %w[D F E], ranked(*people)
  end

  private
    def person(name, progress, goals: [ :goal ])
      Person.new(User.new(id: name.ord, name: name), goals, progress)
    end

    def ranked(*people)
      Ranking.new(people).participants.map { |participant| participant.user.name }
    end
end
