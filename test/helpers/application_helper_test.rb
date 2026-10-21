require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  # current_game is normally exposed as a controller helper_method (see
  # ApplicationController) -- redefined here so helpers that call it work
  # standalone.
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

  def game_with_max_score(slug, points)
    Achievement.create!(game: slug, steam_api_name: "ACH_MAX_#{slug}", name: "Everything", global_percent: 1, points: points,
      rarity_tier: "violet", difficulty_points: points, difficulty_tier: "insane", synced_at: Time.current)
    Current.game = Game.find_by_slug!(slug)
  end

  teardown { Current.game = nil }

  test "score_tier_tooltip leaves out tiers nobody can reach in this game (HoI4 maxes out at Master)" do
    game_with_max_score("hoi4", 6_750)

    assert_equal <<~TEXT.strip, score_tier_tooltip
      Novice (Bronze): 0–499
      Adept (Silver): 500–1,499
      Skilled (Green): 1,500–2,999
      Veteran (Blue): 3,000–4,499
      Expert (Red): 4,500–6,499
      Master (Violet): 6,500+
    TEXT
  end

  test "a game whose maximum is lower still shows its own top tier open-ended" do
    game_with_max_score("vic3", 3_602)

    assert_equal <<~TEXT.strip, score_tier_tooltip
      Novice (Bronze): 0–499
      Adept (Silver): 500–1,499
      Skilled (Green): 1,500–2,999
      Veteran (Blue): 3,000+
    TEXT
  end

  test "a game that can reach Legend lists everything" do
    game_with_max_score("eu4", 10_007)

    assert_match "Legend (Gold): 8,500+", score_tier_tooltip
    assert_equal 7, score_tier_tooltip.lines.size
  end

  test "the viewer's own tier stays listed even above the game's current maximum" do
    game_with_max_score("vic3", 3_602)

    assert_match "Legend (Gold): 8,500+", score_tier_tooltip(9_000)
  end

  test "a game with no achievements loaded yet lists every tier" do
    Current.game = Game.find_by_slug!("ck2")

    assert_equal 7, score_tier_tooltip.lines.size
  end
end
