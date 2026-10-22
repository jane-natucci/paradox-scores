require "test_helper"

class InternalDailyCalculationsTest < ActionDispatch::IntegrationTest
  TOKEN = "s3cret-test-token".freeze

  def get_counts(token: TOKEN, **params)
    stub_module_method(ReportToken, :value, TOKEN) do
      get "/internal/daily_calculations", params: params, headers: token ? { "X-Report-Token" => token } : {}
    end
  end

  def result_on(game, day, steam_id)
    user = User.find_or_create_by!(game: game, steam_id: steam_id) { |u| u.display_name = "P#{steam_id}" }
    Result.snapshot(user).tap { |r| r.update_columns(created_at: day.to_time(:utc) + 12.hours) }
  end

  test "counts calculations per game per UTC day for the days asked for" do
    result_on("hoi4", Date.new(2026, 10, 21), "76500000000000401")
    result_on("hoi4", Date.new(2026, 10, 21), "76500000000000402")
    result_on("hoi4", Date.new(2026, 10, 20), "76500000000000403")
    result_on("eu4", Date.new(2026, 10, 21), "76500000000000404")
    result_on("eu4", Date.new(2026, 10, 10), "76500000000000405") # outside the window

    get_counts(days: 3, until: "2026-10-21")

    assert_response :success
    body = response.parsed_body
    assert_equal %w[2026-10-19 2026-10-20 2026-10-21], body["days"]
    assert_equal [ 0, 1, 2 ], body["games"]["hoi4"]
    assert_equal [ 0, 0, 1 ], body["games"]["eu4"]
    assert_equal [ 0, 0, 0 ], body["games"]["vic3"]
    assert_equal Game::LIVE_SLUGS.sort, body["games"].keys.sort
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "without the token, or with a wrong one, it's a plain 404" do
    get_counts(token: nil)
    assert_response :not_found

    get_counts(token: "wrong")
    assert_response :not_found
  end

  test "when no token is configured at all, nothing gets through, not even an empty one" do
    stub_module_method(ReportToken, :value, nil) do
      get "/internal/daily_calculations", headers: { "X-Report-Token" => "" }
    end

    assert_response :not_found
  end

  test "a bad date or day count falls back to sensible defaults" do
    get_counts(until: "not-a-date", days: "999")

    assert_response :success
    assert_equal 31, response.parsed_body["days"].size
    assert_equal Date.current.iso8601, response.parsed_body["days"].last
  end

  test "REPORT_TOKEN in the environment wins over the credentials" do
    ENV["REPORT_TOKEN"] = "from-the-environment"

    assert_equal "from-the-environment", ReportToken.value
  ensure
    ENV.delete("REPORT_TOKEN")
  end
end
