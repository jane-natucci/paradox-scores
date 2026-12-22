require "test_helper"

# Victoria 3 moved from vic3.jane.berlin to scores.victoria3.net (2026-12).
# The new host is found even though its subdomain ("scores") isn't a slug, and
# in production the old addresses forward to it with the path and query kept.
class GameHostTest < ActionDispatch::IntegrationTest
  test "scores.victoria3.net is Victoria 3" do
    host! "scores.victoria3.net"
    get root_path

    assert_response :success
    assert_select "h1", text: "Victoria 3 Achievement Score"
    assert_select %(link[rel="canonical"][href="https://scores.victoria3.net"])
  end

  test "outside production the old addresses still render, without forwarding" do
    %w[vic3.jane.berlin score.victoria3.net].each do |host|
      host! host
      get root_path

      assert_response :success, host
      assert_select "h1", text: "Victoria 3 Achievement Score"
    end
  end

  test "in production an old address forwards to the new one, keeping path and query" do
    in_production do
      host! "vic3.jane.berlin"
      get "/leaderboard?page=2"
      assert_response :moved_permanently
      assert_equal "https://scores.victoria3.net/leaderboard?page=2", response.location

      host! "score.victoria3.net"
      get root_path
      assert_equal "https://scores.victoria3.net/", response.location
    end
  end

  test "in production a post to an old address forwards as a post (308)" do
    in_production do
      host! "vic3.jane.berlin"
      post bug_reports_path, params: { bug_report_message: "x" }
      assert_response :permanent_redirect
      assert_equal "https://scores.victoria3.net/report-bug", response.location
    end
  end

  test "in production the other games stay where they are" do
    in_production do
      host! "eu4.jane.berlin"
      get root_path
      assert_response :success

      host! "scores.victoria3.net"
      get root_path
      assert_response :success
    end
  end

  private

  def in_production
    production = ActiveSupport::EnvironmentInquirer.new("production")
    stub_module_method(Rails, :env, production) { yield }
  end
end
