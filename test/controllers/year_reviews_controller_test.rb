require "test_helper"

class YearReviewsControllerTest < ActionDispatch::IntegrationTest
  def result_for(name, steam_id, unlocks, game: "vic3", created_at: Time.current)
    Result.create!(game: game, steam_id: steam_id, display_name: name, score: 100, tier_key: "brown", tier_name: "Novice",
                   unlocked_count: unlocks.size, total_achievements_count: 6, created_at: created_at,
                   unlocked_snapshot: unlocks.map { |unlock| { "name" => unlock.titleize, "steam_api_name" => unlock,
                                                               "difficulty_tier" => "easy", "difficulty_points" => 5,
                                                               "unlocked_at" => "2026-07-01T10:00:00Z" } })
  end

  setup do
    @names = %w[ach_a ach_b ach_c ach_d ach_e ach_f]
    @names.each_with_index do |name, i|
      Achievement.create!(game: "vic3", steam_api_name: name, name: name.titleize, global_percent: 10 + i, points: 10,
                          rarity_tier: "brown", difficulty_points: 5, difficulty_tier: "easy", synced_at: Time.current)
    end
  end

  test "shows the player's year and their soulmates, without requiring login" do
    result = result_for("Yearling", "76500000000002001", @names.first(5))
    result_for("Twin", "76500000000002002", @names.first(5))

    get result_year_path(result, 2026)

    assert_response :success
    assert_select "h1", "Yearling's 2026 in Victoria 3"
    assert_select "#soulmates", /Twin/
    assert_select "#soulmates a[href=?]", result_year_path(Result.find_by(display_name: "Twin"), 2026)
    assert_match "July", response.body
    assert_select "#soulmates", /People who play a lot like Yearling\..*friend requests/m
    assert_select "#score-growth", /\+25 points.*from 0 to 25/m
    assert_select "a[href=?]", achievement_path(Achievement.find_by(steam_api_name: "ach_a"))
  end

  test "an older result opens the player's newest one" do
    old = result_for("Yearling", "76500000000002003", @names.first(5), created_at: 2.days.ago)
    latest = result_for("Yearling", "76500000000002003", @names)

    get result_year_path(old, 2026)

    assert_redirected_to result_year_path(latest, 2026)
  end

  test "another game's result goes to that game's site" do
    result = result_for("Elsewhere", "76500000000002004", @names.first(5), game: "hoi4")

    get result_year_path(result, 2026)

    assert_redirected_to "https://hoi4.pdxscore.com#{result_year_path(result, 2026)}"
  end

  test "404s for a year in the future" do
    result = result_for("Yearling", "76500000000002005", @names.first(5))

    get result_year_path(result, Date.current.year + 1)

    assert_response :not_found
  end

  test "the result page links to it in December" do
    result = result_for("Yearling", "76500000000002006", @names.first(5))

    travel_to Date.new(2026, 12, 24) do
      get result_path(result)
    end

    assert_select "a#year-in-review[href=?]", result_year_path(result, 2026), /Yearling's 2026 in Victoria 3/
  end

  test "wishes a merry Christmas in the season of that year only" do
    result = result_for("Yearling", "76500000000002007", @names.first(5))

    travel_to Date.new(2026, 12, 24) do
      get result_year_path(result, 2026)
      assert_select "#season-greeting", /Merry Christmas!.*profitable tooling workshops.* in 2027!/m
      assert_select "#season-greeting a[href=?]", "https://pdxscore.com/", "pdxscore.com"

      get result_year_path(result, 2025)
      assert_select "#season-greeting", false
    end
  end
end
