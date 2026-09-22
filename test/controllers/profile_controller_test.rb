require "test_helper"

class ProfileControllerTest < ActionDispatch::IntegrationTest
  def log_in_as(steam_id, display_name:)
    stub_module_method(Steam::User, :summary, { "personaname" => display_name }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: steam_id }
      end
    end
  end

  test "shows a user's profile without requiring login -- public, like a Result" do
    user = User.create!(game: "vic3", steam_id: "76500000000000099", display_name: "PublicProfile", score: 100,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")

    get profile_path(user)

    assert_response :success
    assert_nil session[:user_id]
    assert_match "PublicProfile", response.body
  end

  test "404s for an unknown user id" do
    get profile_path(id: 999_999)

    assert_response :not_found
  end

  test "shows the user's latest calculated score and tier" do
    user = User.create!(game: "vic3", steam_id: "76500000000000098", display_name: "ScoredPlayer", score: 1577,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")

    get profile_path(user)

    assert_response :success
    assert_match "1577", response.body
    assert_match ScoreTier.for(user.score)[:name], response.body
  end

  test "links the score to the user's latest result" do
    user = User.create!(game: "vic3", steam_id: "76500000000000097", display_name: "ScoreLinkedProfile", score: 777,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    older_result = Result.snapshot(user)
    older_result.update!(created_at: 2.days.ago)
    latest_result = Result.snapshot(user)

    get profile_path(user)

    assert_response :success
    assert_select "a[href=?]", result_path(latest_result), text: "777"
  end

  test "shows the score as plain text (not a broken link) when the user has no result yet" do
    user = User.create!(game: "vic3", steam_id: "76500000000000096", display_name: "NoResultYet", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")

    get profile_path(user)

    assert_response :success
    assert_match "0", response.body
  end

  test "does not link to a same-steam_id result from a different game" do
    user = User.create!(game: "vic3", steam_id: "76500000000000210", display_name: "CrossGamePlayer", score: 42,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    other_game_result = Result.create!(game: "hoi4", steam_id: user.steam_id, display_name: user.display_name,
      score: 999, tier_key: "gold", tier_name: "Legend", total_achievements_count: 1, unlocked_count: 1)

    get profile_path(user)

    assert_response :success
    assert_no_match result_path(other_game_result), response.body
  end

  test "404s for a user id that belongs to a different game" do
    other_game_user = User.create!(game: "hoi4", steam_id: "76500000000000200", display_name: "HOI4 Player", score: 0,
                                    recommended_achievement_ids: [], recommendations_source_hash: "x")

    get profile_path(other_game_user) # request host defaults to vic3.example.com

    assert_response :not_found
  end

  test "orders achievements hardest first" do
    user = User.create!(game: "vic3", steam_id: "76500000000000100", display_name: "Waller", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    easy = Achievement.create!(game: "vic3", steam_api_name: "ACH_EASY", name: "Easy One", description: "d",
      global_percent: 50, points: 10, rarity_tier: "brown", difficulty_tier: "easy", difficulty_points: 10,
      synced_at: Time.current)
    hard = Achievement.create!(game: "vic3", steam_api_name: "ACH_HARD", name: "Hard One", description: "d",
      global_percent: 1, points: 90, rarity_tier: "violet", difficulty_tier: "insane", difficulty_points: 155,
      synced_at: Time.current)

    get profile_path(user)

    assert_response :success
    assert_operator response.body.index(hard.name), :<, response.body.index(easy.name)
  end

  test "does not show another game's achievements" do
    user = User.create!(game: "vic3", steam_id: "76500000000000101", display_name: "Waller2", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    Achievement.create!(game: "hoi4", steam_api_name: "ACH_OTHER_GAME", name: "Other Game Achievement", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")

    get profile_path(user)

    assert_response :success
    assert_no_match "Other Game Achievement", response.body
  end

  test "shows the unlocked icon in color and the locked one grayed out" do
    user = User.create!(game: "vic3", steam_id: "76500000000000102", display_name: "Waller3", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    unlocked = Achievement.create!(game: "vic3", steam_api_name: "ACH_UNLOCKED", name: "Unlocked One", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/unlocked.png")
    locked = Achievement.create!(game: "vic3", steam_api_name: "ACH_LOCKED", name: "Locked One", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/locked.png")
    UserAchievement.create!(user: user, achievement: unlocked, unlocked_at: 1.day.ago)

    get profile_path(user)

    assert_response :success
    doc = Nokogiri::HTML::Document.parse(response.body)
    unlocked_img = doc.at_css("img[src='http://example.com/unlocked.png']")
    locked_img = doc.at_css("img[src='http://example.com/locked.png']")
    assert_no_match(/grayscale/, unlocked_img["class"])
    assert_match(/grayscale/, locked_img["class"])
  end

  test "links each achievement icon to this app's own achievement page" do
    user = User.create!(game: "vic3", steam_id: "76500000000000103", display_name: "Waller4", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_LINKED", name: "Linked One", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")

    get profile_path(user)

    assert_response :success
    assert_select "a[href=?]", achievement_path(achievement)
  end

  test "the tooltip shows tier, unlock date, and a wiki link" do
    user = User.create!(game: "vic3", steam_id: "76500000000000104", display_name: "Waller5", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_TOOLTIP", name: "Tooltip One", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", difficulty_tier: "hard", difficulty_points: 39,
      synced_at: Time.current, icon_url: "http://example.com/icon.png")
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: Time.zone.parse("2026-05-01"))

    get profile_path(user)

    assert_response :success
    assert_match "hard", response.body
    assert_match "Unlocked May 1, 2026", response.body
    assert_match "https://vic3.paradoxwikis.com/Achievements#Tooltip_One", response.body
  end

  test "shows Locked (not a fabricated unlock date) for an achievement the user hasn't unlocked" do
    user = User.create!(game: "vic3", steam_id: "76500000000000105", display_name: "Waller6", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    Achievement.create!(game: "vic3", steam_api_name: "ACH_STILL_LOCKED", name: "Still Locked", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")

    get profile_path(user)

    assert_response :success
    assert_match "Locked", response.body
  end

  test "is linked from the home page when logged in, to the viewer's own profile" do
    log_in_as("76500000000000106", display_name: "Waller7")
    user = User.find_by(game: "vic3", steam_id: "76500000000000106")

    get root_path

    assert_response :success
    assert_match profile_path(user), response.body
  end

  test "shows any visitor a different user's profile, not just their own" do
    viewer_steam_id = "76500000000000107"
    other_user = User.create!(game: "vic3", steam_id: "76500000000000108", display_name: "SomeoneElse", score: 0,
                               recommended_achievement_ids: [], recommendations_source_hash: "x")
    log_in_as(viewer_steam_id, display_name: "Viewer")

    get profile_path(other_user)

    assert_response :success
    assert_match "SomeoneElse", response.body
  end

  test "the tooltip shows the achievement's requirements (Steam's own description)" do
    user = User.create!(game: "vic3", steam_id: "76500000000000113", display_name: "Waller11", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    Achievement.create!(game: "vic3", steam_api_name: "ACH_DESC", name: "Described One",
      description: "Win a war against a country with a bigger army.",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")

    get profile_path(user)

    assert_response :success
    assert_match "Win a war against a country with a bigger army.", response.body
  end

  test "the tooltip shows how many registered users of this game (out of the total) have unlocked it" do
    with_real_cache do
      owner = User.create!(game: "vic3", steam_id: "76500000000000109", display_name: "Waller8", score: 0,
                            recommended_achievement_ids: [], recommendations_source_hash: "x")
      other_unlocker = User.create!(game: "vic3", steam_id: "76500000000000110", display_name: "Waller9", score: 0,
                                     recommended_achievement_ids: [], recommendations_source_hash: "x")
      # Registered for a DIFFERENT game -- must not count toward vic3's total.
      User.create!(game: "hoi4", steam_id: "76500000000000111", display_name: "HOI4Player", score: 0,
                   recommended_achievement_ids: [], recommendations_source_hash: "x")
      achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_STATS", name: "Stats One", description: "d",
        global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")
      UserAchievement.create!(user: owner, achievement: achievement, unlocked_at: 1.day.ago)
      UserAchievement.create!(user: other_unlocker, achievement: achievement, unlocked_at: 1.day.ago)

      get profile_path(owner)

      assert_response :success
      assert_match "2/2 players have this", response.body
    end
  end

  test "caches unlock stats -- a newly recorded unlock doesn't count until the cache expires" do
    with_real_cache do
      owner = User.create!(game: "vic3", steam_id: "76500000000000112", display_name: "Waller10", score: 0,
                            recommended_achievement_ids: [], recommendations_source_hash: "x")
      achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_STATS_CACHED", name: "Cached Stats", description: "d",
        global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")

      get profile_path(owner)
      assert_match "0/1 players have this", response.body

      UserAchievement.create!(user: owner, achievement: achievement, unlocked_at: Time.current)
      get profile_path(owner)
      assert_match "0/1 players have this", response.body

      travel ProfileController::UNLOCK_STATS_CACHE_EXPIRY + 1.second do
        get profile_path(owner)
        assert_match "1/1 players have this", response.body
      end
    end
  end

  test "shows the profile's own unlock history, most recent first" do
    user = User.create!(game: "vic3", steam_id: "76500000000000110", display_name: "Historian", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    older = Achievement.create!(game: "vic3", steam_api_name: "ACH_HIST_OLDER", name: "Older Unlock", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")
    newer = Achievement.create!(game: "vic3", steam_api_name: "ACH_HIST_NEWER", name: "Newer Unlock", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")
    UserAchievement.create!(user: user, achievement: older, unlocked_at: 2.days.ago)
    UserAchievement.create!(user: user, achievement: newer, unlocked_at: 1.day.ago)

    get profile_path(user)

    assert_response :success
    assert_match "Unlock history", response.body
    assert_operator response.body.index("Newer Unlock"), :<, response.body.index("Older Unlock")
    assert_select "h2.text-center", text: "Unlock history"
  end

  test "does not show an 'Unlock history' section for a profile with nothing unlocked yet" do
    user = User.create!(game: "vic3", steam_id: "76500000000000111", display_name: "FreshProfile", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    Achievement.create!(game: "vic3", steam_api_name: "ACH_HIST_LOCKED", name: "Still Locked", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")

    get profile_path(user)

    assert_response :success
    assert_no_match "Unlock history", response.body
  end

  private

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
end
