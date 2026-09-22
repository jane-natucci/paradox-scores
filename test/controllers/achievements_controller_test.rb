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
end
