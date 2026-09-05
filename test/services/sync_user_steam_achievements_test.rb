require "test_helper"

class SyncUserSteamAchievementsTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(game: "vic3", steam_id: "76500000000000001", display_name: "Tester")
    @common = Achievement.create!(game: "vic3", steam_api_name: "ACH_COMMON", name: "Common", global_percent: 60, points: 100, rarity_tier: "brown",
      difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)
    @rare = Achievement.create!(game: "vic3", steam_api_name: "ACH_RARE", name: "Rare", global_percent: 1, points: 900, rarity_tier: "violet",
      difficulty_points: 155, difficulty_tier: "insane", synced_at: Time.current)
  end

  def player_achievements(entries)
    { "achievements" => entries }
  end

  test "upserts unlocked achievements and sums their difficulty points into the user's score" do
    entries = [
      { "apiname" => "ACH_COMMON", "achieved" => 1, "unlocktime" => 1_700_000_000 },
      { "apiname" => "ACH_RARE", "achieved" => 0, "unlocktime" => 0 }
    ]

    stub_module_method(Steam::UserStats, :player_achievements, player_achievements(entries)) do
      SyncUserSteamAchievements.call(@user)
    end

    assert_equal [ @common ], @user.reload.achievements
    assert_equal 10, @user.score
    assert_not_nil @user.synced_at
  end

  test "removes achievements that are no longer unlocked and recomputes the score" do
    UserAchievement.create!(user: @user, achievement: @common, unlocked_at: 1.day.ago)
    UserAchievement.create!(user: @user, achievement: @rare, unlocked_at: 1.day.ago)

    entries = [ { "apiname" => "ACH_RARE", "achieved" => 1, "unlocktime" => 1_700_000_000 } ]

    stub_module_method(Steam::UserStats, :player_achievements, player_achievements(entries)) do
      SyncUserSteamAchievements.call(@user)
    end

    assert_equal [ @rare ], @user.reload.achievements
    assert_equal 155, @user.score
  end

  test "ignores a same-named steam_api_name belonging to a different game" do
    # A regression test: steam_api_name is only unique within a game now
    # that every game shares one achievements table.
    Achievement.create!(game: "hoi4", steam_api_name: "ACH_COMMON", name: "Different game's Common", global_percent: 60,
      points: 999, rarity_tier: "brown", difficulty_points: 999, difficulty_tier: "insane", synced_at: Time.current)

    entries = [ { "apiname" => "ACH_COMMON", "achieved" => 1, "unlocktime" => 1_700_000_000 } ]

    stub_module_method(Steam::UserStats, :player_achievements, player_achievements(entries)) do
      SyncUserSteamAchievements.call(@user)
    end

    assert_equal [ @common ], @user.reload.achievements
    assert_equal 10, @user.score
  end
end
