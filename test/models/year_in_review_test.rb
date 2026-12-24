require "test_helper"

class YearInReviewTest < ActiveSupport::TestCase
  def achievement(name, percent, difficulty, tier: "medium")
    Achievement.create!(game: "eu4", steam_api_name: name, name: name.titleize, global_percent: percent, points: 10,
                        rarity_tier: "brown", difficulty_points: difficulty, difficulty_tier: tier, synced_at: Time.current)
  end

  def result_with(unlocks)
    Result.create!(game: "eu4", steam_id: "76500000000000500", display_name: "Yearly", score: 1, tier_key: "brown",
                   tier_name: "Novice", unlocked_count: unlocks.size, total_achievements_count: 10,
                   unlocked_snapshot: unlocks.map { |name, at| { "name" => name.titleize, "steam_api_name" => name,
                                                                 "difficulty_points" => Achievement.find_by(steam_api_name: name).difficulty_points,
                                                                 "difficulty_tier" => Achievement.find_by(steam_api_name: name).difficulty_tier,
                                                                 "unlocked_at" => at } })
  end

  test "counts only the year's unlocks and picks the hardest, the rarest and the busiest month" do
    achievement("old", 0.1, 90)
    achievement("hard", 5, 50)
    achievement("rare", 0.4, 20)
    achievement("plain", 40, 5)
    review = YearInReview.new(result_with([ [ "plain", "2026-11-03T10:00:00Z" ], [ "rare", "2026-11-01T10:00:00Z" ],
                                            [ "hard", "2026-03-01T10:00:00Z" ], [ "old", "2025-06-01T10:00:00Z" ] ]), 2026)

    assert_equal %w[plain rare hard], review.unlocks.map(&:steam_api_name)
    assert_equal "hard", review.hardest.steam_api_name
    assert_equal "rare", review.rarest.steam_api_name
    assert_in_delta 0.4, review.global_percent(review.rarest)
    assert_equal [ "November", 2 ], review.busiest_month
  end

  test "the rarest card shows another achievement when the hardest is also the rarest" do
    achievement("both", 0.2, 90)
    achievement("next", 3, 10)
    review = YearInReview.new(result_with([ [ "both", "2026-05-01T10:00:00Z" ], [ "next", "2026-05-02T10:00:00Z" ] ]), 2026)

    assert_equal "both", review.hardest.steam_api_name
    assert_equal "next", review.rarest.steam_api_name
  end

  test "a year with nothing unlocked" do
    achievement("old", 1, 10)
    review = YearInReview.new(result_with([ [ "old", "2024-01-01T10:00:00Z" ] ]), 2026)

    assert_not review.any?
    assert_nil review.busiest_month
  end

  test "result pages link to it in December and January only" do
    assert_equal 2026, YearInReview.season_year(Date.new(2026, 12, 24))
    assert_equal 2026, YearInReview.season_year(Date.new(2027, 1, 20))
    assert_nil YearInReview.season_year(Date.new(2027, 2, 1))
  end

  test "the wish for next year is in each game's own terms" do
    assert_match "encirclements and naval landings", YearInReview.new(Result.new(game: "hoi4"), 2026).wish
    assert_match "tooling workshops", YearInReview.new(Result.new(game: "vic3"), 2026).wish
    assert_match "sieges and naval bombardments", YearInReview.new(Result.new(game: "eu4"), 2026).wish
  end

  test "the rarest card skips rare but easy achievements while there are others" do
    achievement("hard", 5, 50)
    achievement("gimmick", 0.8, 5, tier: "very_easy")
    achievement("real", 2, 20)
    review = YearInReview.new(result_with([ [ "hard", "2026-05-01T10:00:00Z" ], [ "gimmick", "2026-05-02T10:00:00Z" ],
                                            [ "real", "2026-05-03T10:00:00Z" ] ]), 2026)

    assert_equal "real", review.rarest.steam_api_name
  end

  test "how the score grew: the points before the year, the year's gain and its months" do
    achievement("before", 10, 30)
    achievement("undated", 10, 7)
    achievement("march", 10, 20)
    achievement("march2", 10, 5)
    achievement("may", 10, 50)
    achievement("later", 10, 99)
    review = YearInReview.new(result_with([ [ "later", "2027-01-05T10:00:00Z" ], [ "may", "2026-05-01T10:00:00Z" ],
                                            [ "march2", "2026-03-09T10:00:00Z" ], [ "march", "2026-03-01T10:00:00Z" ],
                                            [ "before", "2025-12-01T10:00:00Z" ], [ "undated", nil ] ]), 2026)

    travel_to Date.new(2026, 6, 15) do
      assert_equal 37, review.score_at_start
      assert_equal 75, review.points_gained
      assert_equal [ [ 1, 0, 0 ], [ 2, 0, 0 ], [ 3, 25, 2 ], [ 4, 0, 0 ], [ 5, 50, 1 ], [ 6, 0, 0 ] ], review.months
    end
  end
end
