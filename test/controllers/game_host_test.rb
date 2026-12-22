require "test_helper"

# Every game moved to <slug>.pdxscore.com (2026-12). Victoria 3 had been on scores.victoria3.net, before that
# vic3.jane.berlin; the others on <slug>.jane.berlin. In production the old addresses forward to the new ones
# with the path and query kept.
class GameHostTest < ActionDispatch::IntegrationTest
  test "vic3.pdxscore.com is Victoria 3, with its canonical address there" do
    host! "vic3.pdxscore.com"
    get root_path

    assert_response :success
    assert_select "h1", text: "Victoria 3 Achievement Score"
    assert_select %(link[rel="canonical"][href="https://vic3.pdxscore.com"])
  end

  test "outside production the old addresses still render, without forwarding" do
    %w[vic3.jane.berlin scores.victoria3.net score.victoria3.net].each do |host|
      host! host
      get root_path

      assert_response :success, host
      assert_select "h1", text: "Victoria 3 Achievement Score"
    end
  end

  test "in production an old address forwards to the new one, keeping path and query" do
    in_production do
      { "vic3.jane.berlin" => "vic3", "scores.victoria3.net" => "vic3", "score.victoria3.net" => "vic3",
        "eu4.jane.berlin" => "eu4", "hoi4.jane.berlin" => "hoi4" }.each do |old, slug|
        host! old
        get "/leaderboard?page=2"
        assert_response :moved_permanently, old
        assert_equal "https://#{slug}.pdxscore.com/leaderboard?page=2", response.location, old
      end
    end
  end

  test "in production a post to an old address forwards as a post (308)" do
    in_production do
      host! "vic3.jane.berlin"
      post bug_reports_path, params: { bug_report_message: "x" }
      assert_response :permanent_redirect
      assert_equal "https://vic3.pdxscore.com/report-bug", response.location
    end
  end

  test "in production the new addresses answer themselves" do
    in_production do
      %w[vic3 eu4 hoi4 ck3].each do |slug|
        host! "#{slug}.pdxscore.com"
        get root_path
        assert_response :success, slug
      end
    end
  end

  private

  def in_production
    production = ActiveSupport::EnvironmentInquirer.new("production")
    stub_module_method(Rails, :env, production) { yield }
  end
end
