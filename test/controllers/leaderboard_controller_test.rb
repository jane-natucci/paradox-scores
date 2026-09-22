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

  test "excludes users with no score yet" do
    User.create!(game: "vic3", steam_id: "76500000000000320", display_name: "NoScoreYet", score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")

    get leaderboard_path

    assert_response :success
    assert_no_match "NoScoreYet", response.body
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

  test "links each row's name/avatar to that user's profile" do
    user = User.create!(game: "vic3", steam_id: "76500000000000321", display_name: "Linked", score: 500,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")

    get leaderboard_path

    assert_response :success
    assert_select "a[href=?]", profile_path(user), text: /Linked/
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
    assert_equal 5, doc.css("a[title^='Unlock '] img").length
  end

  test "links a recent unlock's icon to this app's own achievement page, not achievements.jane.berlin" do
    user = User.create!(game: "vic3", steam_id: "76500000000000307", display_name: "Unlocker2", score: 10,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_UNLOCK_LINK", name: "Unlock Link", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: Time.current)

    get leaderboard_path

    assert_response :success
    assert_select "a[href=?]", achievement_path(achievement)
    assert_no_match "achievements.jane.berlin", response.body
  end

  test "caches the leaderboard -- a newly qualifying user doesn't show up until the cache expires" do
    with_real_cache do
      User.create!(game: "vic3", steam_id: "76500000000000308", display_name: "First", score: 100,
                   recommended_achievement_ids: [], recommendations_source_hash: "x")
      get leaderboard_path
      assert_match "First", response.body

      User.create!(game: "vic3", steam_id: "76500000000000309", display_name: "SecondLater", score: 200,
                   recommended_achievement_ids: [], recommendations_source_hash: "x")
      get leaderboard_path
      assert_no_match "SecondLater", response.body

      travel LeaderboardController::CACHE_EXPIRY + 1.second do
        get leaderboard_path
        assert_match "SecondLater", response.body
      end
    end
  end

  test "is linked from the home page for every game, logged out" do
    eu4_user = User.create!(game: "eu4", steam_id: "76500000000000310", display_name: "Someone", score: 100,
                             recommended_achievement_ids: [], recommendations_source_hash: "x")
    Result.snapshot(eu4_user)

    get root_path, headers: { "HOST" => "eu4.example.com" }
    assert_response :success
    assert_match leaderboard_path, response.body

    vic3_user = User.create!(game: "vic3", steam_id: "76500000000000311", display_name: "SomeoneElse", score: 100,
                              recommended_achievement_ids: [], recommendations_source_hash: "x")
    Result.snapshot(vic3_user)

    get root_path # request host defaults to vic3.example.com
    assert_response :success
    assert_match leaderboard_path, response.body
  end

  test "is linked from the home page for every game, logged in" do
    stub_module_method(Steam::User, :summary, { "personaname" => "Tester" }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "76500000000000312" }, headers: { "HOST" => "eu4.example.com" }
      end
    end

    get root_path, headers: { "HOST" => "eu4.example.com" }
    assert_response :success
    assert_match leaderboard_path, response.body

    stub_module_method(Steam::User, :summary, { "personaname" => "Tester2" }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "76500000000000313" } # vic3.example.com
      end
    end

    get root_path
    assert_response :success
    assert_match leaderboard_path, response.body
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
