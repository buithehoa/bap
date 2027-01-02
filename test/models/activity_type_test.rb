require "test_helper"

class ActivityTypeTest < ActiveSupport::TestCase
  def mapping
    ProviderActivityType.includes(:activity_type).map do |type|
      [ type.provider, type.provider_type, *type.activity_type.attributes.values_at("code", "name", "unit") ]
    end.sort
  end

  test "seeds create the same types as the fixtures, and leave edited rows alone" do
    expected = mapping
    ProviderActivityType.delete_all
    ActivityType.delete_all
    Rails.application.load_seed
    assert_equal expected, mapping

    ActivityType.find_by!(code: "strength").update!(name: "Gym")
    assert_no_difference([ "ActivityType.count", "ProviderActivityType.count" ]) { Rails.application.load_seed }
    assert_equal "Gym", ActivityType.find_by!(code: "strength").name
  end

  test "Swim, Ride and Run come first, then the rest by name" do
    assert_equal [ "Swim", "Ride", "Run", "Strength", "Yoga" ], ActivityType.in_order.map(&:name)
  end

  test "a provider's type counts toward one activity type only" do
    assert_not ProviderActivityType.new(activity_type: activity_types(:yoga), provider: "strava", provider_type: "Run").valid?
  end

  test "a type with goals can't be deleted" do
    period = Goal.current_period
    users(:one).goals.create!(activity_type: activity_types(:run), target: 5, target_cot: 1, starts_on: period.begin, ends_on: period.end)
    assert_raises(ActiveRecord::DeleteRestrictionError) { activity_types(:run).destroy! }
  end
end
