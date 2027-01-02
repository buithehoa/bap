require "test_helper"

class WeekResultsTest < ActiveSupport::TestCase
  WEEK = Date.new(2026, 12, 21)

  test "lists only members who missed a goal, with one result per cutoff: missed if any goal was, nil if none was checked" do
    add_goal(:one, :run, cot: true, total: false)
    add_goal(:one, :swim, cot: false, total: true)
    add_goal(:one, :yoga, cot: nil, total: nil)
    add_goal(:two, :run, cot: true, total: true)
    add_goal(:facebook_no_email, :run, cot: true, total: false)
    add_goal(:facebook_no_email, :yoga, cot: nil, total: nil) # without a COT, and not checked
    add_goal(:not_connected, :run, cot: nil, total: nil)
    assert_equal [ [ "Facebook Person", true, false ], [ "User One", false, false ] ], rows(WeekResults.find(nil))
  end

  test "a week in which nobody missed a goal is still there, without rows" do
    add_goal(:one, :run, cot: true)
    add_goal(:one, :run, cot: false, week: WEEK - 7)
    newest = WeekResults.find(nil)
    assert_equal [ WEEK, WEEK - 7, [] ], [ newest.period.begin, newest.previous_week, newest.rows ]
  end

  test "members go by name whatever its case, nameless ones last, and only those who missed one that week" do
    users(:one).update!(name: "bình")
    users(:facebook_no_email).update!(name: "An")
    users(:not_connected).update!(name: "Chi")
    %i[ one two facebook_no_email ].each { |user| add_goal(user, :run, cot: false) }
    add_goal(:not_connected, :run, cot: true)
    add_goal(:not_connected, :run, cot: false, week: WEEK - 7)
    assert_equal [ "An", "bình", nil ], rows(WeekResults.find(nil)).map(&:first)
  end

  test "goes from week to week, skipping those without results" do
    [ [ 0, true ], [ 1, nil ], [ 2, false ], [ 4, true ] ].each { |weeks_ago, cot| add_goal(:one, :run, cot: cot, week: WEEK - 7 * weeks_ago) }
    newest = WeekResults.find(nil)
    assert_equal [ WEEK..WEEK + 6, WEEK - 14, nil ], [ newest.period, newest.previous_week, newest.next_week ]
    middle = WeekResults.find((WEEK - 14).to_s)
    assert_equal [ WEEK - 14, WEEK - 28, WEEK ], [ middle.period.begin, middle.previous_week, middle.next_week ]
    oldest = WeekResults.find((WEEK - 28).to_s)
    assert_equal [ nil, WEEK - 14 ], [ oldest.previous_week, oldest.next_week ]
  end

  test "a week that is made up or has no results gives the newest" do
    add_goal(:one, :run, total: false)
    add_goal(:one, :run, week: WEEK - 7)
    [ "abc", "2026-13-45", "", (WEEK - 7).to_s, (WEEK + 1).to_s, "2026-12-21'--", "2" * 200 ].each do |week|
      assert_equal WEEK, WeekResults.find(week).period.begin, week.inspect
    end
  end

  test "there is nothing before the first check" do
    add_goal(:one, :run)
    assert_nil WeekResults.find(nil)
  end

  private
    def add_goal(user, type, cot: nil, total: nil, week: WEEK)
      users(user).goals.create!(activity_type: activity_types(type), target_cot: 1, target: 2,
        starts_on: week, ends_on: week + 6, cot_reached: cot, total_reached: total)
    end

    def rows(results)
      results.rows.map { |row| [ row.user.name, row.cot, row.total ] }
    end
end
