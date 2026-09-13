require "test_helper"

class LeaderboardControllerTest < ActionDispatch::IntegrationTest
  # test.rb sets config.cache_store = :null_store (every read is a miss),
  # which is right for every other test here but would make a caching
  # test meaningless -- swap in a real store just for that one.
  def with_real_cache
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = original_cache
  end

  test "lists users of the current game ranked by score" do
    User.create!(game: "vic3", steam_id: "76500000000000300", display_name: "Lower", score: 100,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")
    User.create!(game: "vic3", steam_id: "76500000000000301", display_name: "Higher", score: 500,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")

    get leaderboard_path

    assert_response :success
    assert_operator response.body.index("Higher"), :<, response.body.index("Lower")
  end

  test "does not show another game's users on the leaderboard" do
    User.create!(game: "hoi4", steam_id: "76500000000000302", display_name: "HOI4 Leader", score: 999,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")

    get leaderboard_path

    assert_response :success
    assert_no_match "HOI4 Leader", response.body
  end

  test "caches per game -- one game's cached leaderboard doesn't leak into another's" do
    with_real_cache do
      vic3_user = User.create!(game: "vic3", steam_id: "76500000000000303", display_name: "Vic3Leader", score: 100,
                                recommended_achievement_ids: [], recommendations_source_hash: "x")
      get leaderboard_path
      assert_match "Vic3Leader", response.body

      hoi4_user = User.create!(game: "hoi4", steam_id: "76500000000000304", display_name: "Hoi4Leader", score: 200,
                                recommended_achievement_ids: [], recommendations_source_hash: "x")

      get leaderboard_path, headers: { "HOST" => "hoi4.example.com" }

      assert_response :success
      assert_match "Hoi4Leader", response.body
      assert_no_match "Vic3Leader", response.body
    end
  end

  test "links the score to the user's latest result" do
    user = User.create!(game: "vic3", steam_id: "76500000000000305", display_name: "LinkedLeader", score: 777,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    get leaderboard_path

    assert_response :success
    assert_select "a[href=?]", result_path(result), text: "777"
  end

  test "shows only the user's own recent unlocks, capped at 5" do
    user = User.create!(game: "vic3", steam_id: "76500000000000306", display_name: "Unlocker", score: 60,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    6.times do |i|
      achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_UNLOCK_#{i}", name: "Unlock #{i}", description: "d",
        global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon#{i}.png")
      UserAchievement.create!(user: user, achievement: achievement, unlocked_at: i.hours.ago)
    end

    get leaderboard_path

    assert_response :success
    doc = Nokogiri::HTML::Document.parse(response.body)
    assert_equal 5, doc.css("img[alt^='Unlock ']").length
  end

  test "does not show another game's recent unlocks" do
    user = User.create!(game: "vic3", steam_id: "76500000000000307", display_name: "SameSteamId", score: 30,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    other_game_achievement = Achievement.create!(game: "hoi4", steam_api_name: "ACH_OTHER", name: "Other Game Unlock",
      description: "d", global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current,
      icon_url: "http://example.com/other.png")
    other_game_user = User.create!(game: "hoi4", steam_id: user.steam_id, display_name: "SameSteamId", score: 30,
                                    recommended_achievement_ids: [], recommendations_source_hash: "x")
    UserAchievement.create!(user: other_game_user, achievement: other_game_achievement, unlocked_at: 1.hour.ago)

    get leaderboard_path

    assert_response :success
    assert_no_match "Other Game Unlock", response.body
  end
end
