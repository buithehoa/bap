require "test_helper"

class RankingTest < ActiveSupport::TestCase
  Person = Struct.new(:user, :goals, :progress)

  test "highest progress first, ties share a rank and go by name" do
    people = [ person("D", 1/4r), person("B", 1/2r), person("C", 1r), person("A", 1/2r) ]
    assert_equal [ [ "C", 1 ], [ "A", 2 ], [ "B", 2 ], [ "D", 4 ] ], ranked(*people)
  end

  test "ranks on exact progress, not the rounded percentage" do
    assert_equal [ [ "B", 1 ], [ "A", 2 ] ], ranked(person("A", 0.641r), person("B", 0.649r))
  end

  test "members waiting for totals, then members without goals, come last and unranked" do
    people = [ person("E", nil, goals: []), person("F", nil), person("D", 0r) ]
    assert_equal [ [ "D", 1 ], [ "F", nil ], [ "E", nil ] ], ranked(*people)
  end

  private
    def person(name, progress, goals: [ :goal ])
      Person.new(User.new(id: name.ord, name: name), goals, progress)
    end

    def ranked(*people)
      Ranking.new(people).entries.map { |entry| [ entry.participant.user.name, entry.rank ] }
    end
end
