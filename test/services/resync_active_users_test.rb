require "test_helper"

class ResyncActiveUsersTest < ActiveSupport::TestCase
  def player_achievements(entries)
    { "achievements" => entries }
  end

  test "re-syncs a recently-active user whose score changed and snapshots a fresh Result" do
    user = User.create!(game: "vic3", steam_id: "76500000000000060", display_name: "Fresh", score: 0,
                         synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_NEW", name: "New One", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)

    stub_module_method(Steam::UserStats, :player_achievements,
      { "achievements" => [ { "apiname" => "ACH_NEW", "achieved" => 1, "unlocktime" => Time.current.to_i } ] }) do
      result = ResyncActiveUsers.call
      assert_equal({ synced: 1, unchanged: 0, failed: 0 }, result)
    end

    assert_equal 19, user.reload.score
    assert_equal 1, Result.where(steam_id: user.steam_id, game: "vic3").count
  end

  test "skips a user outside the active window" do
    user = User.create!(game: "vic3", steam_id: "76500000000000061", display_name: "Stale", score: 0,
                         synced_at: 60.days.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")

    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { raise "should not sync an inactive user" }) do
      result = ResyncActiveUsers.call
      assert_equal({ synced: 0, unchanged: 0, failed: 0 }, result)
    end

    assert_equal 0, user.reload.score
  end

  test "counts a user as unchanged and doesn't snapshot a Result when their score doesn't move" do
    user = User.create!(game: "vic3", steam_id: "76500000000000062", display_name: "Same", score: 0,
                         synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")

    stub_module_method(Steam::UserStats, :player_achievements, player_achievements([])) do
      result = ResyncActiveUsers.call
      assert_equal({ synced: 0, unchanged: 1, failed: 0 }, result)
    end

    assert_equal 0, Result.where(steam_id: user.steam_id, game: "vic3").count
  end

  test "counts a Steam::SteamError (private profile) as failed and keeps going" do
    User.create!(game: "vic3", steam_id: "76500000000000063", display_name: "Private", score: 0,
                 synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")
    other = User.create!(game: "vic3", steam_id: "76500000000000064", display_name: "Public", score: 0,
                          synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_NEW", name: "New One", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)

    call_count = 0
    responder = lambda do |*_args|
      call_count += 1
      raise Steam::SteamError, "private" if call_count == 1

      { "achievements" => [ { "apiname" => "ACH_NEW", "achieved" => 1, "unlocktime" => Time.current.to_i } ] }
    end

    stub_module_method(Steam::UserStats, :player_achievements, responder) do
      result = ResyncActiveUsers.call
      assert_equal({ synced: 1, unchanged: 0, failed: 1 }, result)
    end

    assert_equal 19, other.reload.score
  end
end
