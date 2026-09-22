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

  test "shows a 'now available for' banner linking to every other live game, excluding the current one" do
    get root_path

    assert_response :success
    assert_match "New: now available for", response.body
    # The page's <link rel="canonical"> legitimately points at
    # vic3.jane.berlin -- checking for the game as *link text* (only the
    # banner ever renders an abbreviation as a link's visible content)
    # rather than any href avoids a false match on that unrelated tag.
    assert_no_match ">Vic3</a>", response.body
    assert_match %(href="https://hoi4.jane.berlin">HOI4</a>), response.body
    assert_match %(href="https://ck3.jane.berlin">CK3</a>), response.body
    assert_match %(href="https://ck2.jane.berlin">CK2</a>), response.body
    assert_match %(href="https://eu5.jane.berlin">EU5</a>), response.body
    assert_match %(href="https://eu4.jane.berlin">EU4</a>), response.body
  end
end
