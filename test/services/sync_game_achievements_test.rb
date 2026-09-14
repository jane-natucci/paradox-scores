require "test_helper"

class SyncGameAchievementsTest < ActiveSupport::TestCase
  SCHEMA = {
    "availableGameStats" => {
      "achievements" => [
        { "name" => "ACH_COMMON", "displayName" => "Common One", "description" => "Do a common thing", "icon" => "http://example/common.jpg", "icongray" => "http://example/common_gray.jpg" },
        { "name" => "ACH_RARE", "displayName" => "Rare One", "description" => "Do a rare thing", "icon" => "http://example/rare.jpg", "icongray" => "http://example/rare_gray.jpg" }
      ]
    }
  }.freeze

  PERCENTAGES = [
    { "name" => "ACH_COMMON", "percent" => "60.0" },
    { "name" => "ACH_RARE", "percent" => "0.5" }
  ].freeze

  def sync_with(schema:, percentages:)
    stub_module_method(Steam::UserStats, :game_schema, schema) do
      stub_module_method(Steam::UserStats, :achievement_percentages, percentages) do
        yield
      end
    end
  end

  test "upserts achievements with rarity tier and computes points that sum to ~9999" do
    sync_with(schema: SCHEMA, percentages: PERCENTAGES) { SyncGameAchievements.call(VIC3) }

    common = Achievement.find_by(game: "vic3", steam_api_name: "ACH_COMMON")
    rare = Achievement.find_by(game: "vic3", steam_api_name: "ACH_RARE")

    assert_equal "Common One", common.name
    assert_equal "brown", common.rarity_tier
    assert_equal "violet", rare.rarity_tier

    assert rare.points > common.points, "rarer achievement should be worth more points"
    assert_in_delta 9999, Achievement.where(game: "vic3").sum(:points), 5
  end

  test "re-running the sync updates existing rows instead of duplicating them" do
    sync_with(schema: SCHEMA, percentages: PERCENTAGES) do
      SyncGameAchievements.call(VIC3)
      SyncGameAchievements.call(VIC3)
    end

    assert_equal 2, Achievement.where(game: "vic3").count
  end

  test "skips schema achievements with no matching global percentage" do
    schema_with_extra = {
      "availableGameStats" => {
        "achievements" => SCHEMA["availableGameStats"]["achievements"] + [
          { "name" => "ACH_UNKNOWN", "displayName" => "Unknown", "description" => "?", "icon" => "", "icongray" => "" }
        ]
      }
    }

    sync_with(schema: schema_with_extra, percentages: PERCENTAGES) { SyncGameAchievements.call(VIC3) }

    assert_nil Achievement.find_by(game: "vic3", steam_api_name: "ACH_UNKNOWN")
  end

  test "recomputing points for one game doesn't touch another game's achievements" do
    # A regression test for a real bug: recompute_points! used to run
    # unscoped, pulling every game's achievements into the same rarity
    # normalization pool once a second game's rows shared the table.
    other_game = Achievement.create!(game: "hoi4", steam_api_name: "ACH_OTHER", name: "Other", global_percent: 1,
      points: 12_345, rarity_tier: "violet", synced_at: Time.current)

    sync_with(schema: SCHEMA, percentages: PERCENTAGES) { SyncGameAchievements.call(VIC3) }

    assert_equal 12_345, other_game.reload.points
    assert_in_delta 9999, Achievement.where(game: "vic3").sum(:points), 5
  end

  test "rewrites icon URLs off Steam's dead CDN domain onto the live one" do
    schema_with_dead_cdn = {
      "availableGameStats" => {
        "achievements" => [
          { "name" => "ACH_COMMON", "displayName" => "Common One", "description" => "d",
            "icon" => "https://steamcdn-a.akamaihd.net/steamcommunity/public/images/apps/529340/abc123.jpg",
            "icongray" => "https://steamcdn-a.akamaihd.net/steamcommunity/public/images/apps/529340/def456.jpg" }
        ]
      }
    }

    sync_with(schema: schema_with_dead_cdn, percentages: [ { "name" => "ACH_COMMON", "percent" => "60.0" } ]) do
      SyncGameAchievements.call(VIC3)
    end

    common = Achievement.find_by(game: "vic3", steam_api_name: "ACH_COMMON")
    assert_equal "https://shared.akamai.steamstatic.com/community_assets/images/apps/529340/abc123.jpg", common.icon_url
    assert_equal "https://shared.akamai.steamstatic.com/community_assets/images/apps/529340/def456.jpg", common.icon_gray_url
  end

  test "leaves an icon URL that's already on the live CDN domain untouched" do
    sync_with(schema: SCHEMA, percentages: PERCENTAGES) { SyncGameAchievements.call(VIC3) }

    common = Achievement.find_by(game: "vic3", steam_api_name: "ACH_COMMON")
    assert_equal "http://example/common.jpg", common.icon_url
  end
end
