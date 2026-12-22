require "test_helper"

class AchievementTest < ActiveSupport::TestCase
  test "rarity_tier_for buckets by global unlock percentage" do
    assert_equal "violet", Achievement.rarity_tier_for(0.5)
    assert_equal "violet", Achievement.rarity_tier_for(1.5)
    assert_equal "red", Achievement.rarity_tier_for(3)
    assert_equal "green", Achievement.rarity_tier_for(8)
    assert_equal "yellow", Achievement.rarity_tier_for(12)
    assert_equal "brown", Achievement.rarity_tier_for(80)
  end

  test "a player's frontier is the hardest tier with at least 3 unlocks at or above it, not one lucky hard one" do
    user = User.create!(game: "vic3", steam_id: "76500000000000777", display_name: "Mostly Medium")
    unlock = lambda do |tier, count|
      count.times do |i|
        achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_#{tier}_#{i}", name: "#{tier} #{i}", description: "d",
          global_percent: 5, points: 5, rarity_tier: "red", difficulty_points: 5, difficulty_tier: tier, synced_at: Time.current)
        UserAchievement.create!(user: user, achievement: achievement, unlocked_at: Time.current)
      end
    end

    assert_equal(-1, Achievement.furthest_tier_index_for(user))
    unlock.call("very_hard", 1)
    unlock.call("easy", 5)
    assert_equal "easy", Achievement::DIFFICULTY_TIERS_ASCENDING[Achievement.furthest_tier_index_for(user)]
    unlock.call("medium", 2)
    assert_equal "medium", Achievement::DIFFICULTY_TIERS_ASCENDING[Achievement.furthest_tier_index_for(user)],
                 "very_hard plus two medium make three at medium or above"
  end
end
