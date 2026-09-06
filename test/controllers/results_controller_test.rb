require "test_helper"

class ResultsControllerTest < ActionDispatch::IntegrationTest
  test "shows a result without requiring login" do
    user = User.create!(game: "vic3", steam_id: "76500000000000012", display_name: "Public Viewer", score: 3130,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_nil session[:user_id]
    assert_match "3130", response.body
    assert_match "Public Viewer", response.body
  end

  test "404s for an unknown result id" do
    get result_path(id: 999_999)

    assert_response :not_found
  end

  test "does not offer to create a chain on a shared result page -- there's no current_user to attribute it to" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_ONE", name: "One", description: "d",
      global_percent: 50, points: 10, rarity_tier: "brown", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)
    user = User.create!(game: "vic3", steam_id: "76500000000000013", display_name: "Public Viewer", score: 10,
                         recommended_achievement_ids: [ achievement.id ], recommended_reason: "Because.", recommendations_source_hash: "x")
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_match achievement.name, response.body
    assert_no_match "Create a chain for these on jane.berlin/achievements", response.body
  end
end
