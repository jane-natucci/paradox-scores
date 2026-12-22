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

  test "has no list of recent unlocks: only the recent calculations under the login form" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_GONE", name: "Fresh Unlock", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", synced_at: Time.current, icon_url: "http://example.com/icon.png")
    user = User.create!(game: "vic3", steam_id: "76500000000000074", display_name: "Unlocker", score: 10,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: 1.hour.ago)
    Result.snapshot(user)

    get root_path

    assert_response :success
    assert_match "Recently calculated", response.body
    assert_no_match "Recent unlocks", response.body
    # (The example carousel above may show the player's achievement wall, so look only below it.)
    assert_no_match "Fresh Unlock", response.body[response.body.index("Recently calculated")..]
  end

  test "shows the sample player's latest result as an example under the login form" do
    sample_id = Game::SAMPLE_STEAM_ID
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_NEXT", name: "Next One", description: "d",
      global_percent: 10, points: 10, rarity_tier: "green", difficulty_tier: "hard", difficulty_points: 39,
      synced_at: Time.current, icon_url: "http://example.com/icon.png")
    sample = User.create!(game: "vic3", steam_id: sample_id, display_name: "Sample Player", score: 1062,
                          avatar_url: "https://avatars.steamstatic.com/sample_full.jpg",
                          recommended_achievement_ids: [ achievement.id ], recommendations_source_hash: "x")
    old_result = Result.snapshot(sample)
    old_result.update!(created_at: 1.day.ago)
    latest = Result.snapshot(sample)

    get root_path

    assert_response :success
    assert_match "For example", response.body
    assert_match result_path(latest), response.body
    assert_match "Next One", response.body
    assert_match "+39", response.body
  end

  test "the examples are the sample player, then two top scorers with different scores, the same two all day" do
    sample_id = Game::SAMPLE_STEAM_ID
    featured_result(sample_id, "Sample Player", 1000)
    featured_result("76500000000000101", "Top", 3600)
    featured_result("76500000000000102", "Tied With Top", 3600)
    featured_result("76500000000000103", "Second", 3200)
    featured_result("76500000000000104", "Third", 3100)
    featured_result("76500000000000105", "Fourth", 3000)

    travel_to Date.new(2026, 12, 22).noon do
      first = carousel_names
      assert_equal "Sample Player", first.first
      assert_equal 3, first.size
      assert_not_includes first, "Tied With Top"
      order = %w[Top Second Third Fourth]
      assert_equal first.drop(1).sort_by { |name| order.index(name) }, first.drop(1), "highest score first"
      assert_equal first, carousel_names # the same all day
    end

    days = (0...10).map { |offset| travel_to(Date.new(2026, 12, 22 + offset).noon) { carousel_names.drop(1) } }
    assert_operator days.uniq.size, :>, 1, "a different two on some days"
    assert days.flatten.uniq.all? { |name| %w[Top Second Third Fourth].include?(name) }
  end

  test "a result without recommendations is never featured" do
    sample_id = Game::SAMPLE_STEAM_ID
    featured_result(sample_id, "Sample Player", 1000)
    featured_result("76500000000000111", "No Recommendations", 3600, recommendations: false)
    featured_result("76500000000000112", "Second", 3200)
    featured_result("76500000000000113", "Third", 3100)

    names = carousel_names
    assert_not_includes names, "No Recommendations"
    assert_equal [ "Sample Player", "Second", "Third" ], names
  end

  test "the front page for visitors shows only News in the header, the other pages keep Cockpit and Find" do
    get root_path
    assert_select "header a[href=?]", news_index_path
    assert_select "header a[href=?]", cockpit_path, count: 0
    assert_select "header button[data-action='achievement-search#open']", count: 0
    assert_select "[data-achievement-search-target='panel']" # the "f" key still finds achievements

    get leaderboard_path
    assert_select "header a[href=?]", cockpit_path
    assert_select "header button[data-action='achievement-search#open']"
  end

  test "shows no examples when nobody has a result yet" do
    get root_path
    assert_no_match "For example", response.body
  end

  test "without the sample player's result, the examples are three top scorers, on every game" do
    host! "hoi4.jane.berlin"
    [ [ "76500000000000301", "First", 900 ], [ "76500000000000302", "Second", 800 ],
      [ "76500000000000303", "Third", 700 ] ].each do |steam_id, name, score|
      featured_result(steam_id, name, score, game: "hoi4")
    end

    assert_equal %w[First Second Third], carousel_names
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

  test "a top scorer with no picture of their own (Steam's question mark) is not featured" do
    featured_result(Game::SAMPLE_STEAM_ID, "Jane", 900)
    featured_result("76500000000000011", "Faceless", 5000).update!(
      avatar_url: "https://avatars.steamstatic.com/#{SampleResults::STEAM_DEFAULT_AVATAR}_full.jpg")
    featured_result("76500000000000012", "Blank", 4000).update!(avatar_url: nil)
    featured_result("76500000000000013", "Pictured", 3000)

    assert_equal %w[Jane Pictured], carousel_names
  end

  test "the sample player is featured only on Victoria 3 and EU4, elsewhere only top scorers" do
    featured_result(Game::SAMPLE_STEAM_ID, "Jane", 900, game: "hoi4")
    featured_result("76500000000000021", "Top", 5000, game: "hoi4")
    host! "hoi4.example.com"
    assert_equal %w[Top], carousel_names

    featured_result(Game::SAMPLE_STEAM_ID, "Jane", 900, game: "eu4")
    host! "eu4.example.com"
    assert_equal %w[Jane], carousel_names
  end

  private

  def featured_result(steam_id, name, score, recommendations: true, game: "vic3")
    achievement = Achievement.find_or_create_by!(game: game, steam_api_name: "ACH_FEATURED") do |a|
      a.assign_attributes(name: "Featured Next", description: "d", global_percent: 10, points: 10, rarity_tier: "green",
                          difficulty_tier: "hard", difficulty_points: 39, synced_at: Time.current)
    end
    user = User.create!(game: game, steam_id: steam_id, display_name: name, score: score,
                        avatar_url: "https://avatars.steamstatic.com/#{steam_id}_full.jpg",
                        recommended_achievement_ids: recommendations ? [ achievement.id ] : [], recommendations_source_hash: "x")
    Result.snapshot(user)
  end

  # The names on the example cards, in order.
  def carousel_names
    get root_path
    css_select("[data-sample-carousel-target='slide'] p.truncate").map { |p| p.text.strip }
  end
end
