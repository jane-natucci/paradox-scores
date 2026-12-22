require "test_helper"

class TechLibraryButtonTest < ActionDispatch::IntegrationTest
  {
    "vic3" => "https://victoria3.net/",
    "eu4" => "https://eu4tech.jane.berlin/",
    "eu5" => "https://eu5tech.jane.berlin/",
    "ck3" => "https://ck3tech.jane.berlin/"
  }.each do |slug, url|
    test "#{slug}: a cog in the corner leads to its tech library" do
      host! "#{slug}.example.com"

      get root_path

      assert_response :success
      assert_select "a#tech-library[href=?]", url
      assert_select "a#tech-library svg"
      assert_select "a#tech-library[title^='Tech library:']"
      assert_select "a#tech-library[aria-label^='Open the tech library']"
    end
  end

  %w[hoi4 ck2].each do |slug|
    test "#{slug}: no tech library, so no cog" do
      host! "#{slug}.example.com"

      get root_path

      assert_response :success
      assert_select "#tech-library", 0
    end
  end

  test "the cog is on every kind of page, not just the home page" do
    host! "eu4.example.com"

    get news_index_path
    assert_select "a#tech-library[href=?]", "https://eu4tech.jane.berlin/"

    get leaderboard_path
    assert_select "a#tech-library[href=?]", "https://eu4tech.jane.berlin/"
  end

  test "every tech url is https on a jane.berlin subdomain, or victoria3.net for Victoria 3" do
    Game::ALL.select { |game| game[:tech_url] }.each do |game|
      assert_match %r{\Ahttps://([a-z0-9]+\.jane\.berlin|victoria3\.net)/\z}, game[:tech_url]
      assert game[:tech_name].present?, game[:slug]
    end
  end

  # --- the tab icon: the tech library's own ---

  %w[eu4 vic3 eu5 ck3 hoi4].each do |slug|
    test "#{slug}: the tab icon is its own badge, and the file exists" do
      host! "#{slug}.example.com"

      get root_path

      href = css_select("link[rel=icon]").map { |link| link["href"] }
      assert_equal 1, href.size
      assert_match %r{\A/assets/favicons/#{slug}-[0-9a-f]+\.svg\z}, href.first
      assert Rails.root.join("app/assets/images/favicons/#{slug}.svg").exist?
    end
  end

  %w[ck2].each do |slug|
    test "#{slug}: keeps the shared tab icon until it has a badge of its own" do
      host! "#{slug}.example.com"

      get root_path

      assert_equal [ "/icon.png", "/icon.svg" ], css_select("link[rel=icon]").map { |link| link["href"] }
    end
  end

  test "every favicon is a 32x32 SVG badge with its content inside the canvas" do
    Dir[Rails.root.join("app/assets/images/favicons/*.svg")].each do |file|
      svg = File.read(file)
      assert_match(/viewBox="0 0 32 32"/, svg, file)
      assert_match(/<circle cx="16" cy="16" r="15"/, svg, file)
    end
  end
end
