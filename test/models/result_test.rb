require "test_helper"

class ResultTest < ActiveSupport::TestCase
  test "snapshot captures the user's current score, tier, unlocked count, and recommendations" do
    user = User.create!(game: "vic3", steam_id: "76500000000000010", display_name: "Snapshotter", score: 3500,
                         recommended_achievement_ids: [], recommendations_source_hash: "x", recommended_reason: "Because.")
    unlocked = Achievement.create!(game: "vic3", steam_api_name: "ACH_UNLOCKED", name: "Unlocked", global_percent: 50, points: 10, rarity_tier: "brown", synced_at: Time.current)
    Achievement.create!(game: "vic3", steam_api_name: "ACH_OTHER", name: "Other", global_percent: 20, points: 20, rarity_tier: "yellow", synced_at: Time.current)
    recommended = Achievement.create!(game: "vic3", steam_api_name: "ACH_REC", name: "Recommended", description: "Do it", global_percent: 2, points: 90, rarity_tier: "violet", synced_at: Time.current, icon_gray_url: "http://example/icon.jpg")
    # Another game's achievement -- must not count toward this user's total_achievements_count.
    Achievement.create!(game: "hoi4", steam_api_name: "ACH_HOI4", name: "HOI4 thing", global_percent: 20, points: 20, rarity_tier: "yellow", synced_at: Time.current)
    UserAchievement.create!(user: user, achievement: unlocked, unlocked_at: Time.current)
    user.update!(recommended_achievement_ids: [ recommended.id ])

    result = Result.snapshot(user)

    assert_equal "vic3", result.game
    assert_equal user.steam_id, result.steam_id
    assert_equal user.display_name, result.display_name
    assert_equal 3500, result.score
    assert_equal "blue", result.tier_key
    assert_equal "Veteran", result.tier_name
    assert_equal 1, result.unlocked_count
    assert_equal 3, result.total_achievements_count
    assert_equal "Because.", result.recommended_reason

    snapshot_achievement = result.recommended_achievements.first
    assert_equal "Recommended", snapshot_achievement.name
    assert_equal "ACH_REC", snapshot_achievement.steam_api_name
    assert_equal "violet", snapshot_achievement.rarity_tier

    unlocked_snapshot = result.unlocked_achievements.first
    assert_equal "Unlocked", unlocked_snapshot.name
    assert_equal "ACH_UNLOCKED", unlocked_snapshot.steam_api_name
    assert_kind_of Time, unlocked_snapshot.unlocked_at
  end

  test "unlocked_achievements parses unlocked_at back into a Time after a DB round-trip" do
    user = User.create!(game: "vic3", steam_id: "76500000000000013", display_name: "Reloader", score: 50,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_R", name: "R", global_percent: 5, points: 10, rarity_tier: "red", synced_at: Time.current)
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: Time.zone.parse("2024-03-01 12:00:00"))

    result = Result.snapshot(user).reload

    assert_equal "Mar  1, 2024", result.unlocked_achievements.first.unlocked_at.strftime("%b %e, %Y")
  end

  test "recommended_achievements survives the underlying Achievement later changing or being deleted" do
    user = User.create!(game: "vic3", steam_id: "76500000000000011", display_name: "Snapshotter2", score: 100,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_TEMP", name: "Original Name", global_percent: 5, points: 30, rarity_tier: "red", synced_at: Time.current)
    user.update!(recommended_achievement_ids: [ achievement.id ])

    result = Result.snapshot(user)
    achievement.destroy!

    assert_equal "Original Name", result.reload.recommended_achievements.first.name
  end

  test "harder_snapshot/harder_reason are blank until populate_harder! is called" do
    user = User.create!(game: "vic3", steam_id: "76500000000000031", display_name: "Blank", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")

    result = Result.snapshot(user)

    assert_empty result.harder_snapshot
    assert_nil result.harder_reason
    assert_empty result.harder_achievements
  end

  test "populate_harder! fills in harder_snapshot/harder_reason after the fact, in the given order" do
    user = User.create!(game: "vic3", steam_id: "76500000000000032", display_name: "Populated", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    second = Achievement.create!(game: "vic3", steam_api_name: "ACH_HARDER_2", name: "Second", description: "d", global_percent: 1, points: 90, rarity_tier: "violet", synced_at: Time.current)
    first = Achievement.create!(game: "vic3", steam_api_name: "ACH_HARDER_1", name: "First", description: "d", global_percent: 3, points: 60, rarity_tier: "red", synced_at: Time.current)

    result.populate_harder!([ first.id, second.id ], "A real step up.")

    assert_equal [ "First", "Second" ], result.reload.harder_achievements.map(&:name)
    assert_equal "A real step up.", result.harder_reason
  end

  test "harder_achievements survives the underlying Achievement later being deleted" do
    user = User.create!(game: "vic3", steam_id: "76500000000000033", display_name: "Survivor", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_HARDER_TEMP", name: "Original Harder Name", global_percent: 1, points: 90, rarity_tier: "violet", synced_at: Time.current)

    result.populate_harder!([ achievement.id ], "Because.")
    achievement.destroy!

    assert_equal "Original Harder Name", result.reload.harder_achievements.first.name
  end

  test "an old result's icons on Steam's dead image domain are shown from the live one" do
    dead = "https://steamcdn-a.akamaihd.net/steamcommunity/public/images/apps/394360/abc123.jpg"
    live = "https://shared.akamai.steamstatic.com/community_assets/images/apps/394360/abc123.jpg"
    entry = { "name" => "New One", "steam_api_name" => "ACH_NEW", "icon_url" => dead, "icon_gray_url" => dead }
    result = Result.create!(game: "hoi4", steam_id: "76500000000000099", display_name: "Old", score: 100,
                            tier_key: "blue", tier_name: "Veteran", unlocked_count: 1, total_achievements_count: 1,
                            recommended_snapshot: [ entry ], harder_snapshot: [ entry ],
                            unlocked_snapshot: [ entry.merge("unlocked_at" => Time.current.iso8601) ]).reload

    assert_equal live, result.unlocked_achievements.first.icon_url
    assert_equal live, result.recommended_achievements.first.icon_gray_url
    assert_equal live, result.harder_achievements.first.icon_url
    assert_equal dead, result.unlocked_snapshot.first["icon_url"], "the stored snapshot itself is left as it was"
  end

  test "an old result for a game whose old icons still work keeps them as stored" do
    dead_domain = "https://steamcdn-a.akamaihd.net/steamcommunity/public/images/apps/1158310/abc123.jpg"
    result = Result.create!(game: "ck3", steam_id: "76500000000000098", display_name: "Old", score: 100,
                            tier_key: "blue", tier_name: "Veteran", unlocked_count: 1, total_achievements_count: 1,
                            recommended_snapshot: [],
                            unlocked_snapshot: [ { "name" => "X", "steam_api_name" => "ACH_X", "icon_url" => dead_domain } ]).reload

    assert_equal dead_domain, result.unlocked_achievements.first.icon_url
  end

  test "snapshot_or_reuse makes a new result when the latest has no recommendations but the player now has some" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_REC", name: "Rec", description: "d", global_percent: 10,
      points: 10, rarity_tier: "green", difficulty_tier: "hard", difficulty_points: 39, synced_at: Time.current)
    user = User.create!(game: "vic3", steam_id: "76500000000000201", display_name: "Fixed Later", score: 10,
                        recommended_achievement_ids: [], recommendations_source_hash: "x")
    incomplete = Result.snapshot(user)

    assert_equal incomplete, Result.snapshot_or_reuse(user), "nothing to recommend: reused as before"

    user.update!(recommended_achievement_ids: [ achievement.id ])
    fresh = Result.snapshot_or_reuse(user)

    assert_not_equal incomplete, fresh
    assert_equal [ "Rec" ], fresh.recommended_snapshot.map { |entry| entry["name"] }
    assert_equal fresh, Result.snapshot_or_reuse(user), "and that one is reused"
  end
end
