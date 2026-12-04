require "test_helper"

class ConnectionTest < ActiveSupport::TestCase
  test "a Strava athlete belongs to one Bap user" do
    copy = users(:not_connected).connections.new(connections(:one_strava).attributes.slice("provider", "uid", "access_token", "refresh_token", "expires_at"))
    assert_not copy.valid?
    assert_includes copy.errors[:uid], "has already been taken"
    assert_raises(ActiveRecord::RecordNotUnique) { copy.save!(validate: false) }
  end

  test "a user has one connection per service" do
    second = users(:one).connections.new(provider: "strava", uid: "9999", access_token: "a", refresh_token: "r", expires_at: 1.hour.from_now)
    assert_not second.valid?
    assert_includes second.errors[:provider], "has already been taken"
  end

  test "only known services" do
    assert_not Connection.new(provider: "garmin").valid?
  end

  test "tokens are encrypted at rest" do
    assert connections(:one_strava).encrypted_attribute?(:access_token)
    assert connections(:one_strava).encrypted_attribute?(:refresh_token)
    assert_equal "access-one", connections(:one_strava).access_token
  end

  test "user is connected once a connection exists" do
    assert users(:one).connected?
    assert_not users(:not_connected).connected?
  end
end
