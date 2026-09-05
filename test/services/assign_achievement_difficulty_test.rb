require "test_helper"
require "securerandom"

class AssignAchievementDifficultyTest < ActiveSupport::TestCase
  # A unique slug/file per test -- tests run across parallel worker
  # processes (see test_helper's `parallelize`), and disk files aren't
  # isolated per worker the way DB transactions are, so a shared literal
  # path here would race between tests running at the same time.
  def fake_game
    { slug: "testgame_#{SecureRandom.hex(4)}" }
  end

  def with_data_file(game, contents)
    data_file = Rails.root.join("db/data/achievement_difficulty/#{game[:slug]}.yml")
    data_file.write(contents.to_yaml)
    yield
  ensure
    data_file.delete
  end

  test "assigns difficulty tier and points by name, scoped to the given game" do
    game = fake_game
    Achievement.create!(game: game[:slug], steam_api_name: "ACH_A", name: "Shared Name", global_percent: 50,
      points: 10, rarity_tier: "brown", synced_at: Time.current)
    # Same achievement NAME in a different game -- must not be touched.
    other_game = Achievement.create!(game: "vic3", steam_api_name: "ACH_A", name: "Shared Name", global_percent: 50,
      points: 10, rarity_tier: "brown", synced_at: Time.current)

    with_data_file(game, { "Shared Name" => "hard" }) { AssignAchievementDifficulty.call(game) }

    assigned = Achievement.find_by(game: game[:slug], steam_api_name: "ACH_A")
    assert_equal "hard", assigned.difficulty_tier
    assert_equal Achievement::DIFFICULTY_POINTS.fetch("hard"), assigned.difficulty_points

    assert_nil other_game.reload.difficulty_tier
  end

  test "skips uncategorized (uc) entries instead of raising" do
    game = fake_game
    Achievement.create!(game: game[:slug], steam_api_name: "ACH_UC", name: "Uncategorized Thing", global_percent: 50,
      points: 10, rarity_tier: "brown", synced_at: Time.current)

    with_data_file(game, { "Uncategorized Thing" => "uc" }) do
      assert_nothing_raised { AssignAchievementDifficulty.call(game) }
    end

    assert_nil Achievement.find_by(game: game[:slug], steam_api_name: "ACH_UC").difficulty_tier
  end

  test "logs a warning instead of raising when no matching achievement exists" do
    game = fake_game
    with_data_file(game, { "Nonexistent Achievement" => "easy" }) do
      assert_nothing_raised { AssignAchievementDifficulty.call(game) }
    end
  end

  test "matches names case- and punctuation-insensitively" do
    # Regression test: confirmed live that Victoria 3's wiki sometimes
    # disagrees with Steam's real displayName on capitalization ("An
    # Empire Under the Pun" vs Steam's "An Empire under the Pun"), and
    # both curly quotes/ellipsis (already seen with EU4) and straight
    # ones show up depending on which side you're looking at.
    game = fake_game
    Achievement.create!(game: game[:slug], steam_api_name: "ACH_CASE", name: "an empire under the pun",
      global_percent: 50, points: 10, rarity_tier: "brown", synced_at: Time.current)
    Achievement.create!(game: game[:slug], steam_api_name: "ACH_PUNCT", name: "Our Words are Backed...",
      global_percent: 50, points: 10, rarity_tier: "brown", synced_at: Time.current)

    with_data_file(game, { "An Empire Under the Pun" => "very_hard", "Our Words are Backed…" => "hard" }) do
      AssignAchievementDifficulty.call(game)
    end

    assert_equal "very_hard", Achievement.find_by(game: game[:slug], steam_api_name: "ACH_CASE").difficulty_tier
    assert_equal "hard", Achievement.find_by(game: game[:slug], steam_api_name: "ACH_PUNCT").difficulty_tier
  end
end
