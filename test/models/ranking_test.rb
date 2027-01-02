require "test_helper"

class RankingTest < ActiveSupport::TestCase
  Person = Struct.new(:user, :goals, :due_progress, :progress)

  test "highest progress first, ties go by name" do
    people = [ person("D", 1/4r), person("B", 1/2r), person("C", 1r), person("A", 1/2r) ]
    assert_equal %w[C A B D], ranked(*people)
  end

  test "equal progress toward what is due goes by the week's progress" do
    assert_equal %w[C B A], ranked(person("A", 1r, week: 0.3r), person("B", 1r, week: 0.5r), person("C", 1r, week: 1r))
  end

  test "sorts on exact progress, not the rounded percentage" do
    assert_equal %w[B A], ranked(person("A", 0.641r), person("B", 0.649r))
  end

  test "members waiting for totals, then members without goals, come last" do
    people = [ person("E", nil, goals: []), person("F", nil), person("D", 0r) ]
    assert_equal %w[D F E], ranked(*people)
  end

  private
    def person(name, due_progress, week: due_progress, goals: [ :goal ])
      Person.new(User.new(id: name.ord, name: name), goals, due_progress, week)
    end

    def ranked(*people)
      Ranking.new(people).participants.map { |participant| participant.user.name }
    end
end
