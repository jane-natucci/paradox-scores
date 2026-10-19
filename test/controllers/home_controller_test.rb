require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "shows recent results, newest first, when logged out" do
    older_user = User.create!(game: "vic3", steam_id: "76500000000000020", display_name: "Older", score: 100,
                               recommended_achievement_ids: [], recommendations_source_hash: "x")
    newer_user = User.create!(game: "vic3", steam_id: "76500000000000021", display_name: "Newer", score: 200,
                               recommended_achievement_ids: [], recommendations_source_hash: "x")
    older_result = Result.snapshot(older_user)
    older_result.update!(created_at: 1.hour.ago)
    newer_result = Result.snapshot(newer_user)

    get root_path

    assert_response :success
    assert_match "Newer", response.body
    assert_match "Older", response.body
    assert_operator response.body.index(result_path(newer_result)), :<, response.body.index(result_path(older_result))
    assert_match "Show all", response.body
    assert_match results_path, response.body
  end

  test "does not show another game's recent results" do
    other_game_user = User.create!(game: "hoi4", steam_id: "76500000000000029", display_name: "HOI4 Player", score: 100,
                                    recommended_achievement_ids: [], recommendations_source_hash: "x")
    Result.snapshot(other_game_user)

    get root_path

    assert_response :success
    assert_no_match "HOI4 Player", response.body
  end

  test "shows recent unlocks by default" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_SHOWN", name: "Shown Unlock", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")
    user = User.create!(game: "vic3", steam_id: "76500000000000074", display_name: "Unlocker", score: 10,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: 1.hour.ago)

    get root_path

    assert_response :success
    assert_match "Recent unlocks", response.body
    assert_match "Shown Unlock", response.body
  end

  test "can be switched off again with HomeController::SHOW_RECENT_UNLOCKS, even when there are unlocks to show" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_HIDDEN", name: "Hidden Unlock", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")
    user = User.create!(game: "vic3", steam_id: "76500000000000075", display_name: "Unlocker", score: 10,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: 1.hour.ago)

    stub_const(HomeController, :SHOW_RECENT_UNLOCKS, false) { get root_path }

    assert_response :success
    assert_no_match "Recent unlocks", response.body
    assert_no_match "Hidden Unlock", response.body
  end

  # HomeController::SHOW_RECENT_UNLOCKS is on (see that constant's comment);
  # the test above keeps the off switch covered.
  test "shows recent unlocks for current_game only, newest first, with a relative link" do
    vic3_achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_VIC3", name: "Vic3 Ach", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/vic3.png")
    vic3_achievement2 = Achievement.create!(game: "vic3", steam_api_name: "ACH_VIC3_2", name: "Vic3 Ach 2", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/vic3-2.png")
    hoi4_achievement = Achievement.create!(game: "hoi4", steam_api_name: "ACH_HOI4", name: "HOI4 Ach", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/hoi4.png")
    vic3_user = User.create!(game: "vic3", steam_id: "76500000000000070", display_name: "Vic3Unlocker", score: 10,
                              recommended_achievement_ids: [], recommendations_source_hash: "x")
    hoi4_user = User.create!(game: "hoi4", steam_id: "76500000000000071", display_name: "HOI4Unlocker", score: 10,
                              recommended_achievement_ids: [], recommendations_source_hash: "x")
    UserAchievement.create!(user: vic3_user, achievement: vic3_achievement, unlocked_at: 2.hours.ago)
    UserAchievement.create!(user: vic3_user, achievement: vic3_achievement2, unlocked_at: 1.hour.ago)
    UserAchievement.create!(user: hoi4_user, achievement: hoi4_achievement, unlocked_at: 30.minutes.ago)

    get root_path

    assert_response :success
    assert_match "Recent unlocks", response.body
    assert_match "Vic3 Ach", response.body
    assert_match "Vic3 Ach 2", response.body
    # Only the current subdomain's own game shows here now -- see
    # HomeController#recent_unlocks.
    assert_no_match "HOI4 Ach", response.body
    assert_select "a[href=?]", achievement_path(vic3_achievement)
    assert_operator response.body.index("Vic3 Ach 2"), :<, response.body.index(">Vic3 Ach<")
  end

  test "excludes an unlock older than the 2-week recent-unlocks window" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_OLD", name: "Old Unlock", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")
    user = User.create!(game: "vic3", steam_id: "76500000000000072", display_name: "OldUnlocker", score: 10,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: 3.weeks.ago)

    get root_path

    assert_response :success
    assert_no_match "Old Unlock", response.body
  end

  test "shows a 'Show more' control only once there are more recent unlocks than the visible cap" do
    achievements = 11.times.map do |i|
      Achievement.create!(game: "vic3", steam_api_name: "ACH_MANY_#{i}", name: "Many #{i}", description: "d",
        global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon#{i}.png")
    end
    user = User.create!(game: "vic3", steam_id: "76500000000000073", display_name: "Prolific", score: 10,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievements.each_with_index { |achievement, i| UserAchievement.create!(user: user, achievement: achievement, unlocked_at: i.hours.ago) }

    get root_path

    assert_response :success
    assert_match "Show more", response.body
    doc = Nokogiri::HTML::Document.parse(response.body)
    assert_equal 11, doc.css("[data-controller='reveal'] li").length
    assert_equal 1, doc.css("[data-controller='reveal'] li.hidden").length
  end

  test "does not show recent results (or crash) when there are none yet" do
    get root_path

    assert_response :success
    assert_no_match "Recently calculated", response.body
  end

  test "does not show recent results when logged in -- shows the user's own dashboard instead" do
    stub_module_method(Steam::User, :summary, { "personaname" => "LoggedIn" }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "76500000000000022" }
      end
    end

    get root_path

    assert_response :success
    assert_no_match "Recently calculated", response.body
  end

  test "offers to create a chain on the achievements app from the logged-in dashboard" do
    Achievement.create!(game: "vic3", steam_api_name: "ACH_ONE", name: "One", description: "d",
      global_percent: 50, points: 10, rarity_tier: "brown", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)

    # No OPENAI_API_KEY in the test environment -- RecommendNextAchievements
    # rescues that into its deterministic fallback (see #fetch_recommendation),
    # so this stays offline and gives a real, non-empty recommended list.
    stub_module_method(Steam::User, :summary, { "personaname" => "LoggedIn" }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "76500000000000023" }
      end
    end

    get root_path

    assert_response :success
    assert_match "Create a chain for these on achievements.jane.berlin", response.body
    assert_match "https://achievements.jane.berlin/login/steam_id?", response.body
    assert_match "steam_app_id=529340", response.body
  end

  test "links a recommended achievement's name and icon to this app's own achievement page" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_REC", name: "Recommended One", description: "d",
      global_percent: 50, points: 10, rarity_tier: "brown", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)

    stub_module_method(Steam::User, :summary, { "personaname" => "Recommended" }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "76500000000000024" }
      end
    end

    get root_path

    assert_response :success
    assert_select "a[href=?]", achievement_path(achievement)
    assert_no_match "achievements.jane.berlin/achievement/", response.body
  end

  test "links an unlocked achievement in the dashboard's history to this app's own achievement page" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_HIST", name: "History One", description: "d",
      global_percent: 50, points: 10, rarity_tier: "brown", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)

    stub_module_method(Steam::User, :summary, { "personaname" => "Historian" }) do
      stub_module_method(Steam::UserStats, :player_achievements,
        { "achievements" => [ { "apiname" => "ACH_HIST", "achieved" => 1, "unlocktime" => Time.current.to_i } ] }) do
        post login_path, params: { profile_url: "76500000000000025" }
      end
    end

    get root_path

    assert_response :success
    assert_select "a[href=?]", achievement_path(achievement)
    assert_no_match "achievements.jane.berlin/achievement/", response.body
  end
end
