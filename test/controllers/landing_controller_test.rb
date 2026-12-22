require "test_helper"

class LandingControllerTest < ActionDispatch::IntegrationTest
  setup { host! "pdxscore.com" }

  test "pdxscore.com has a big button for each featured game, the others in a line below" do
    get "/"

    assert_response :success
    assert_select "h1", text: "PDX Score"
    assert_select "a[href=?]", "https://vic3.pdxscore.com", text: /Victoria 3/
    assert_select "a[href=?]", "https://eu4.pdxscore.com", text: /Europa Universalis IV/
    assert_select "a[href=?]", "https://hoi4.pdxscore.com", text: /Hearts of Iron IV/
    assert_select "a[href=?]", "https://ck3.pdxscore.com", text: "Crusader Kings III"
    assert_select "a[href=?]", "https://ck2.pdxscore.com", count: 0
    assert_select "a[href=?]", "https://eu5.pdxscore.com", count: 0
    assert_select %(link[rel="canonical"][href="https://pdxscore.com/"])
  end

  test "it has its own robots.txt and sitemap" do
    get "/robots.txt"
    assert_includes response.body, "Sitemap: https://pdxscore.com/sitemap.xml"

    get "/sitemap.xml"
    assert_includes response.body, "<loc>https://pdxscore.com/</loc>"
  end

  test "in production www.pdxscore.com forwards to pdxscore.com" do
    production = ActiveSupport::EnvironmentInquirer.new("production")
    stub_module_method(Rails, :env, production) do
      host! "www.pdxscore.com"
      get "/"
      assert_response :moved_permanently
      assert_equal "https://pdxscore.com/", response.location

      host! "pdxscore.com"
      get "/"
      assert_response :success
    end
  end

  test "a game's own site is not the main page" do
    host! "vic3.pdxscore.com"
    get "/"
    assert_select "h1", text: "Victoria 3 Achievement Score"
  end
end
