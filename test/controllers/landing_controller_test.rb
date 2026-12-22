require "test_helper"

class LandingControllerTest < ActionDispatch::IntegrationTest
  setup { host! "pdxscore.com" }

  test "pdxscore.com has a big button with the game's Steam icon for Victoria 3, EU4 and HOI4, then a line for CK3 and EU5" do
    get "/"

    assert_response :success
    assert_select "h1", text: "PDX Score"
    assert_select "a[href=?]", "https://vic3.pdxscore.com", text: /Victoria 3/
    assert_select "a[href=?]", "https://eu4.pdxscore.com", text: /Europa Universalis IV/
    assert_select "a[href=?]", "https://hoi4.pdxscore.com", text: /Hearts of Iron IV/
    assert_select "a img[src^=?]", "https://shared.akamai.steamstatic.com/community_assets/images/apps/", count: 3
    assert_select "p", text: /and also\s+CK3, EU5/
    assert_select "a[href=?]", "https://ck3.pdxscore.com", text: "CK3"
    assert_select "a[href=?]", "https://eu5.pdxscore.com", text: "EU5"
    assert_select "a[href=?]", "https://ck2.pdxscore.com", count: 0
    assert_select %(link[rel="canonical"][href="https://pdxscore.com/"])
  end

  test "a carousel shows the sample player's Victoria 3 result, then one top scorer per other game, each on its own site" do
    sample = example("vic3", Game::SAMPLE_STEAM_ID, "Jane", 900)
    eu4 = example("eu4", "76500000000000001", "Euro", 5000)
    example("hoi4", "76500000000000002", "Iron", 4000, recommendations: false)
    ck3 = example("ck3", "76500000000000003", "King", 3000)

    get "/"

    assert_select "[data-controller='sample-carousel']"
    assert_equal %w[Jane Euro King], css_select("[data-sample-carousel-target='slide'] p.truncate").map { |p| p.text.strip }
    assert_select "a[href=?]", "https://vic3.pdxscore.com/results/#{sample.id}", text: /For example, Victoria 3/
    assert_select "a[href=?]", "https://eu4.pdxscore.com/results/#{eu4.id}", text: /For example, Europa Universalis IV/
    assert_select "a[href=?]", "https://ck3.pdxscore.com/results/#{ck3.id}"
  end

  test "no carousel when there are no results yet" do
    get "/"
    assert_select "[data-controller='sample-carousel']", count: 0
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

  private

  def example(game, steam_id, name, score, recommendations: true)
    achievement = Achievement.find_or_create_by!(game: game, steam_api_name: "ACH_FEATURED") do |a|
      a.assign_attributes(name: "Featured Next", description: "d", global_percent: 10, points: 10, rarity_tier: "green",
                          difficulty_tier: "hard", difficulty_points: 39, synced_at: Time.current)
    end
    user = User.create!(game: game, steam_id: steam_id, display_name: name, score: score,
                        avatar_url: "https://avatars.steamstatic.com/#{steam_id}_full.jpg",
                        recommended_achievement_ids: recommendations ? [ achievement.id ] : [], recommendations_source_hash: "x")
    Result.snapshot(user)
  end
end
