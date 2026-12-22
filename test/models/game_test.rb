require "test_helper"

class GameTest < ActiveSupport::TestCase
  test "find_by_subdomain finds a known game" do
    game = Game.find_by_subdomain("vic3")

    assert_equal "Victoria 3", game[:name]
    assert_equal 529_340, game[:steam_app_id]
  end

  test "find_by_subdomain returns nil for an unknown slug" do
    assert_nil Game.find_by_subdomain("not-a-game")
  end

  test "find_by_slug! raises for an unknown slug" do
    assert_raises(ArgumentError) { Game.find_by_slug!("not-a-game") }
  end

  test "Victoria 3 lives on scores.victoria3.net, the others on <slug>.jane.berlin" do
    assert_equal "https://scores.victoria3.net", Game.url(Game.find_by_subdomain("vic3"))
    assert_equal "https://eu4.jane.berlin", Game.url(Game.find_by_subdomain("eu4"))
    assert_equal "hoi4.jane.berlin", Game.host(Game.find_by_subdomain("hoi4"))
  end

  test "find_by_host knows a game's own host and its old ones, nothing else" do
    %w[scores.victoria3.net score.victoria3.net vic3.jane.berlin].each do |host|
      assert_equal "vic3", Game.find_by_host(host)&.dig(:slug), host
    end
    assert_nil Game.find_by_host("eu4.jane.berlin")
    assert_nil Game.find_by_host("victoria3.net")
    assert_nil Game.find_by_host("evil.example.com")
  end

  test "every game has a unique slug and steam_app_id" do
    assert_equal Game::ALL.size, Game::ALL.map { |g| g[:slug] }.uniq.size
    assert_equal Game::ALL.size, Game::ALL.map { |g| g[:steam_app_id] }.uniq.size
  end
end
