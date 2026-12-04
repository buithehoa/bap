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

  test "access_token! returns the stored token while it has over 5 minutes left" do
    connection = connections(:one_strava)
    connection.update!(expires_at: 6.minutes.from_now)
    assert_equal "access-one", connection.access_token!
  end

  test "access_token! refreshes an expiring token and stores the rotated refresh token" do
    connection = connections(:one_strava)
    connection.update!(expires_at: 4.minutes.from_now)
    expires_at = 6.hours.from_now.to_i
    stub_strava(:refresh) do |token|
      assert_equal "refresh-one", token
      { "access_token" => "access-new", "refresh_token" => "refresh-new", "expires_at" => expires_at }
    end

    assert_equal "access-new", connection.access_token!
    connection.reload
    assert_equal [ "access-new", "refresh-new", expires_at ], [ connection.access_token, connection.refresh_token, connection.expires_at.to_i ]
  end

  test "access_token! uses tokens another request already rotated" do
    connection = connections(:one_strava)
    connection.update!(expires_at: 1.minute.ago)
    stale = Connection.find(connection.id)
    connection.update!(access_token: "rotated-access", refresh_token: "rotated-refresh", expires_at: 6.hours.from_now)
    stub_strava(:refresh) { raise StravaApi::Unauthorized }

    assert_equal "rotated-access", stale.access_token!
  end

  test "access_token! raises when Strava rejects the refresh token" do
    connection = connections(:one_strava)
    connection.update!(expires_at: 1.minute.ago)
    stub_strava(:refresh) { raise StravaApi::Unauthorized }
    assert_raises(StravaApi::Unauthorized) { connection.access_token! }
  end
end
