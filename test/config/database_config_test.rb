require "test_helper"

class DatabaseConfigTest < ActiveSupport::TestCase
  test "production uses one SQLite file per database on the storage volume" do
    configs = ActiveRecord::Base.configurations.configs_for(env_name: "production")

    assert_equal %w[primary cache queue cable], configs.map(&:name)
    assert configs.all? { |c| c.adapter == "sqlite3" }
    assert_equal %w[storage/production.sqlite3 storage/production_cache.sqlite3
                    storage/production_queue.sqlite3 storage/production_cable.sqlite3],
                 configs.map(&:database)
    assert configs.all? { |c| c.configuration_hash[:timeout] == 5000 }
    assert_nil configs.first.configuration_hash[:idle_timeout]
  end
end
