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
end
