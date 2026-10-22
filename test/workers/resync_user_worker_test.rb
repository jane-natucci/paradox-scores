require "test_helper"

class ResyncUserWorkerTest < ActiveSupport::TestCase
  test "re-syncs a user's Steam data, without ever snapshotting a Result" do
    user = User.create!(game: "vic3", steam_id: "76500000000000073", display_name: "Fresh", score: 0,
                         synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")
    Achievement.create!(game: "vic3", steam_api_name: "ACH_NEW", name: "New One", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)

    stub_module_method(Steam::UserStats, :player_achievements,
      { "achievements" => [ { "apiname" => "ACH_NEW", "achieved" => 1, "unlocktime" => Time.current.to_i } ] }) do
      assert_no_difference "Result.count" do
        ResyncUserWorker.new.perform(user.id)
      end
    end

    assert_equal 19, user.reload.score
    assert_equal 0, Result.where(steam_id: user.steam_id, game: "vic3").count
  end

  test "does nothing if the user no longer exists" do
    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { raise "should not sync a deleted user" }) do
      assert_nothing_raised { ResyncUserWorker.new.perform(-1) }
    end
  end

  test "swallows Steam::SteamError (private profile) rather than raising" do
    user = User.create!(game: "vic3", steam_id: "76500000000000074", display_name: "Private", score: 0,
                         synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")

    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { raise Steam::SteamError, "private" }) do
      assert_nothing_raised { ResyncUserWorker.new.perform(user.id) }
    end

    assert_equal 0, user.reload.score
  end

  test "lets an unexpected error raise, for Sidekiq's own retry/Sentry handling" do
    user = User.create!(game: "vic3", steam_id: "76500000000000075", display_name: "Boom", score: 0,
                         synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")

    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { raise "boom" }) do
      assert_raises(RuntimeError) { ResyncUserWorker.new.perform(user.id) }
    end
  end

  test "runs on the resync queue, and skips the playtime call that background refreshes can't afford" do
    assert_equal "resync", ResyncUserWorker.get_sidekiq_options["queue"].to_s
    user = User.create!(game: "vic3", steam_id: "76500000000000076", display_name: "NoPlaytime", score: 0,
                         synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")
    SyncUserPlaytime.enabled = true

    stub_module_method(Steam::Player, :owned_games, ->(*, **) { flunk "the background refresh must not fetch playtime" }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        ResyncUserWorker.new.perform(user.id)
      end
    end
  ensure
    SyncUserPlaytime.enabled = false
  end
end
