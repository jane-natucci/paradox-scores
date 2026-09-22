require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  # current_game is normally exposed as a controller helper_method (see
  # ApplicationController) -- redefined here so helpers that call it
  # (other_live_games_by_activity, game_abbreviation) work standalone.
  def current_game
    Current.game
  end
  test "score_tier and score_tier_name are front-loaded across the 7 tiers" do
    assert_equal "brown", score_tier(0)
    assert_equal "Novice", score_tier_name(0)

    assert_equal "yellow", score_tier(500)
    assert_equal "Adept", score_tier_name(1499)

    assert_equal "green", score_tier(1500)
    assert_equal "Skilled", score_tier_name(2999)

    assert_equal "blue", score_tier(3000)
    assert_equal "Veteran", score_tier_name(4499)

    assert_equal "red", score_tier(4500)
    assert_equal "Expert", score_tier_name(6499)

    assert_equal "violet", score_tier(6500)
    assert_equal "Master", score_tier_name(8499)

    assert_equal "gold", score_tier(8500)
    assert_equal "Legend", score_tier_name(9999)
  end

  test "every tier has a non-blank encouraging message" do
    ScoreTier::ALL.each do |tier|
      assert tier[:message].present?, "#{tier[:name]} is missing a message"
    end
  end

  test "score_tier_tooltip lists all 7 tiers ascending with correct ranges" do
    tooltip = score_tier_tooltip

    assert_equal <<~TEXT.strip, tooltip
      Novice (Bronze): 0–499
      Adept (Silver): 500–1,499
      Skilled (Green): 1,500–2,999
      Veteran (Blue): 3,000–4,499
      Expert (Red): 4,500–6,499
      Master (Violet): 6,500–8,499
      Legend (Gold): 8,500+
    TEXT
  end

  test "other_live_games_by_activity excludes the current game and sorts the rest by Result count, most first" do
    Current.game = VIC3
    User.create!(game: "ck3", steam_id: "1", display_name: "A", score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x").then { |u| Result.snapshot(u) }
    2.times do |i|
      user = User.create!(game: "hoi4", steam_id: "hoi4-#{i}", display_name: "B#{i}", score: 0,
                           recommended_achievement_ids: [], recommendations_source_hash: "x")
      Result.snapshot(user)
    end

    slugs = other_live_games_by_activity.map { |game| game[:slug] }

    assert_not_includes slugs, "vic3"
    assert_equal Game::LIVE_SLUGS.size - 1, slugs.size
    assert_equal %w[hoi4 ck3], slugs.first(2)
  ensure
    Current.game = nil
  end

  test "game_abbreviation returns the short, commonly-used form for every live game" do
    Game::LIVE_SLUGS.each do |slug|
      game = Game.find_by_slug!(slug)
      assert_equal ApplicationHelper::GAME_ABBREVIATIONS.fetch(slug), game_abbreviation(game)
    end
  end
end
