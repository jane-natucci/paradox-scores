require "test_helper"

class SeoControllerTest < ActionDispatch::IntegrationTest
  def achievement(game, name, api = name.parameterize)
    Achievement.create!(game: game, steam_api_name: api, name: name, description: "Do #{name}.", global_percent: 5, points: 10,
      rarity_tier: "green", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current, icon_url: "https://img.example/#{api}.jpg")
  end

  test "robots.txt names the sitemap of the game's own subdomain" do
    host! "eu5.example.com"
    get "/robots.txt"

    assert_response :success
    assert_match "text/plain", response.media_type
    assert_includes response.body, "Sitemap: https://eu5.pdxscore.com/sitemap.xml"
    assert_includes response.body, "Disallow: /cockpit"
  end

  test "each game's sitemap lists its own front page and achievements, and only those" do
    mine = achievement("eu5", "Windmill")
    other = achievement("vic3", "Railways")
    host! "eu5.example.com"
    get "/sitemap.xml"

    assert_response :success
    assert_match "xml", response.media_type
    assert_includes response.body, "<loc>https://eu5.pdxscore.com/</loc>"
    assert_includes response.body, "<loc>https://eu5.pdxscore.com/leaderboard</loc>"
    assert_includes response.body, "<loc>https://eu5.pdxscore.com/achievements/#{mine.id}</loc>"
    assert_not_includes response.body, "/achievements/#{other.id}<"
    assert_not_includes response.body, "eu4.pdxscore.com"
  end

  test "an achievement page uses its own icon as the preview image and carries structured data" do
    a = achievement("vic3", "Railways")
    get achievement_path(a)

    assert_select %(meta[property="og:image"][content="https://img.example/railways.jpg"])
    assert_select %(link[rel="canonical"][href="#{achievement_url(a)}"])
    assert_select %(script[type="application/ld+json"]), text: /BreadcrumbList/
  end

  test "a news post names its own title and takes the origin site as its canonical address" do
    post = NewsPost.create!(title: "Bigger lists", body: "The lists are **bigger** now.", published_at: 1.day.ago)
    get news_path(post)

    assert_select "title", text: /Bigger lists/
    assert_select %(link[rel="canonical"][href="https://achievements.jane.berlin/news/#{post.id}"])
  end

  test "pages without their own address say so instead of pointing at the front page; personal pages are noindex" do
    user = User.create!(game: "vic3", steam_id: "76500000000000099", display_name: "Someone", score: 100,
                        recommended_achievement_ids: [], recommendations_source_hash: "x")
    get profile_path(user)

    assert_select %(link[rel="canonical"][href="https://vic3.pdxscore.com/profile/#{user.id}"])
    assert_select %(meta[name="robots"][content="noindex, follow"])
  end

  test "ordinary pages stay indexable" do
    get leaderboard_path

    assert_select %(meta[name="robots"][content="index, follow"])
  end
end
