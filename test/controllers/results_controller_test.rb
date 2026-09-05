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
end
