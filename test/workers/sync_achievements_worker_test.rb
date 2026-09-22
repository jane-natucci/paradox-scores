require "test_helper"

class SyncAchievementsWorkerTest < ActiveSupport::TestCase
  test "syncs every game in Game::ALL" do
    synced_slugs = []

    stub_module_method(SyncGameAchievements, :call, ->(game) { synced_slugs << game[:slug] }) do
      SyncAchievementsWorker.new.perform
    end

    assert_equal Game::ALL.map { |game| game[:slug] }, synced_slugs
  end
end
