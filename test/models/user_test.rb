require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "harder_achievements is empty when nothing has been requested yet" do
    user = User.create!(game: "vic3", steam_id: "76500000000000040", display_name: "NoHarder", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")

    assert_empty user.harder_achievements
  end

  test "harder_achievements resolves ids in the stored order" do
    user = User.create!(game: "vic3", steam_id: "76500000000000041", display_name: "Ordered", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    second = Achievement.create!(game: "vic3", steam_api_name: "ACH_H2", name: "Second", description: "d", global_percent: 1, points: 90, rarity_tier: "violet", synced_at: Time.current)
    first = Achievement.create!(game: "vic3", steam_api_name: "ACH_H1", name: "First", description: "d", global_percent: 3, points: 60, rarity_tier: "red", synced_at: Time.current)
    user.update!(harder_achievement_ids: [ first.id, second.id ], harder_reason: "Because.")

    assert_equal [ "First", "Second" ], user.harder_achievements.map(&:name)
  end

  test "harder_achievements excludes a pick the player has since unlocked normally" do
    user = User.create!(game: "vic3", steam_id: "76500000000000042", display_name: "Unlocked", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    stale = Achievement.create!(game: "vic3", steam_api_name: "ACH_STALE", name: "Stale", description: "d", global_percent: 1, points: 90, rarity_tier: "violet", synced_at: Time.current)
    still_locked = Achievement.create!(game: "vic3", steam_api_name: "ACH_STILL_LOCKED", name: "Still Locked", description: "d", global_percent: 3, points: 60, rarity_tier: "red", synced_at: Time.current)
    user.update!(harder_achievement_ids: [ stale.id, still_locked.id ], harder_reason: "Because.")
    UserAchievement.create!(user: user, achievement: stale, unlocked_at: Time.current)

    assert_equal [ "Still Locked" ], user.harder_achievements.map(&:name)
  end
end
