require "test_helper"

class AchievementsControllerTest < ActionDispatch::IntegrationTest
  test "GET show displays the achievement's name, description, and wiki difficulty link, without requiring login" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_ONE", name: "One", description: "Do the thing.",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)

    get achievement_path(achievement)

    assert_response :success
    assert_nil session[:user_id]
    assert_match "One", response.body
    assert_match "Do the thing.", response.body
    assert_select "a[href=?]", "https://vic3.paradoxwikis.com/Achievements#One"
  end

  test "GET show lists who's unlocked it, most recent first, with the unlock date" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_TWO", name: "Two", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    older_user = User.create!(game: "vic3", steam_id: "76500000000000060", display_name: "Older", score: 19,
                               recommended_achievement_ids: [], recommendations_source_hash: "x")
    newer_user = User.create!(game: "vic3", steam_id: "76500000000000061", display_name: "Newer", score: 19,
                               recommended_achievement_ids: [], recommendations_source_hash: "x")
    UserAchievement.create!(user: older_user, achievement: achievement, unlocked_at: 2.days.ago)
    UserAchievement.create!(user: newer_user, achievement: achievement, unlocked_at: 1.day.ago)

    get achievement_path(achievement)

    assert_response :success
    assert_match "Unlocked by 2 players", response.body
    assert_operator response.body.index("Newer"), :<, response.body.index("Older")
    assert_select "a[href=?]", profile_path(newer_user)
    assert_select "a[href=?]", profile_path(older_user)
  end

  test "GET show sorts a timestamp-less unlock (Steam reports no unlocktime for it) last, not first" do
    # Confirmed live: eu4.jane.berlin/achievements/315 showed a player with
    # a null unlocked_at at the very TOP of the list. Postgres sorts NULL
    # first under a plain `ORDER BY unlocked_at DESC`, not last -- the
    # unlocked_at: :desc shorthand doesn't add NULLS LAST on its own.
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_NULL_TS", name: "NullTimestamp", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    timestamped_user = User.create!(game: "vic3", steam_id: "76500000000000062", display_name: "Timestamped", score: 19,
                                     recommended_achievement_ids: [], recommendations_source_hash: "x")
    no_timestamp_user = User.create!(game: "vic3", steam_id: "76500000000000063", display_name: "NoTimestamp", score: 19,
                                      recommended_achievement_ids: [], recommendations_source_hash: "x")
    UserAchievement.create!(user: timestamped_user, achievement: achievement, unlocked_at: 1.day.ago)
    UserAchievement.create!(user: no_timestamp_user, achievement: achievement, unlocked_at: nil)

    get achievement_path(achievement)

    assert_response :success
    assert_operator response.body.index("Timestamped"), :<, response.body.index("NoTimestamp")
  end

  test "GET show says so when nobody's unlocked it yet" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_THREE", name: "Three", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)

    get achievement_path(achievement)

    assert_response :success
    assert_match "Unlocked by 0 players", response.body
    assert_match "Nobody's unlocked this yet.", response.body
  end

  test "GET show 404s for another game's achievement" do
    other_game_achievement = Achievement.create!(game: "hoi4", steam_api_name: "ACH_HOI4", name: "HOI4 Only", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)

    get achievement_path(other_game_achievement)

    assert_response :not_found
  end

  test "GET show 404s for an unknown achievement id" do
    get achievement_path(id: 999_999)

    assert_response :not_found
  end

  test "GET index lists this game's achievements as JSON for the search box, not another game's" do
    Achievement.create!(game: "vic3", steam_api_name: "ACH_SEARCH", name: "Findable", description: "Do a thing.",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    Achievement.create!(game: "hoi4", steam_api_name: "ACH_OTHER", name: "Elsewhere", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)

    get achievements_path(format: :json)

    assert_response :success
    names = response.parsed_body.map { |entry| entry["name"] }
    assert_includes names, "Findable"
    assert_not_includes names, "Elsewhere"
    entry = response.parsed_body.find { |e| e["name"] == "Findable" }
    assert_equal [ "description", "icon_url", "id", "name", "tier" ], entry.keys.sort
    assert_equal "medium", entry["tier"]
    assert_no_match(/public/, response.headers["Cache-Control"].to_s)
  end

  test "every page carries the search dialog and a Find button" do
    get leaderboard_path # (not the visitors' front page: its header is only the name and News)

    assert_select "body[data-controller='achievement-search']"
    assert_select "[data-achievement-search-target='input']"
    assert_select "header button[data-action='achievement-search#open']"
  end

  test "the sign-in links tell crawlers not to follow them, and robots.txt keeps them out of the sign-in paths" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_NF", name: "NF", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)

    get achievement_path(achievement)

    assert_select "a[href*='/steam/login'][rel='nofollow']"
    get "/robots.txt"
    %w[/steam/ /cockpit /report-bug].each { |path| assert_includes response.body, "Disallow: #{path}" }
  end
  test "GET show links the countries an EU4 achievement names to their page in the EU4 tech library" do
    achievement = Achievement.create!(game: "eu4", steam_api_name: "achievement_liberty_or_death", name: "Liberty or Death",
      description: "Start as USA in 1776 bookmark and own all your cores.",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    data = { "default_date" => "1444.11.11", "names" => { "USA" => [ "USA", "1776.7.4" ] } }
    CountryLinks.reset!
    Rails.configuration.x.country_links_source = ->(_) { data }
    host! "eu4.example.com"

    get achievement_path(achievement)

    assert_response :success
    assert_select "a[href=?]", "https://eu4tech.jane.berlin/#USA/overview/1776.7.4", text: "USA"
  ensure
    Rails.configuration.x.country_links_source = ->(_base) { nil }
    CountryLinks.reset!
  end
end
