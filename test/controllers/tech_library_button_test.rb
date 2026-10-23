require "test_helper"

class TechLibraryButtonTest < ActionDispatch::IntegrationTest
  {
    "vic3" => "https://vic3tech.jane.berlin/",
    "eu4" => "https://eu4tech.jane.berlin/",
    "eu5" => "https://eu5tech.jane.berlin/"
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

  %w[hoi4 ck3 ck2].each do |slug|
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

  test "every tech url is https on a jane.berlin subdomain" do
    Game::ALL.select { |game| game[:tech_url] }.each do |game|
      assert_match %r{\Ahttps://[a-z0-9]+\.jane\.berlin/\z}, game[:tech_url]
      assert game[:tech_name].present?, game[:slug]
    end
  end
end
