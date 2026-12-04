# Tests never call Strava. Every StravaApi call goes through this double, which
# returns what the test stubbed (by default an empty week and a successful
# revoke) and raises for anything unstubbed. StravaApi's own tests set
# FakeStravaApi.passthrough to reach the real code, with Net::HTTP swapped out.
module FakeStravaApi
  mattr_accessor :stubs, default: {}
  mattr_accessor :passthrough, default: false

  def self.reset
    self.passthrough = false
    self.stubs = { activities: [], revoke: true }
  end

  %i[ revoke refresh activities ].each do |name|
    define_method(name) do |*args, **kwargs|
      return super(*args, **kwargs) if FakeStravaApi.passthrough

      stub = FakeStravaApi.stubs.fetch(name) { raise "Unstubbed Strava call: StravaApi.#{name}" }
      stub.respond_to?(:call) ? stub.call(*args, **kwargs) : stub
    end
  end
end

StravaApi.singleton_class.prepend(FakeStravaApi)

module StravaApiTestHelper
  # stub_strava(:activities, [ ... ]) or stub_strava(:refresh) { |token| ... } (a block may raise).
  def stub_strava(name, value = nil, &block)
    FakeStravaApi.stubs[name] = block || value
  end

  def strava_activity(sport_type, distance: 0, moving_time: 0, start_date: Time.current)
    { "sport_type" => sport_type, "type" => sport_type, "distance" => distance.to_f,
      "moving_time" => moving_time, "start_date" => start_date.utc.iso8601 }
  end
end

ActiveSupport.on_load(:active_support_test_case) do
  include StravaApiTestHelper
  setup { FakeStravaApi.reset }
end
