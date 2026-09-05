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

  test "every game has a unique slug and steam_app_id" do
    assert_equal Game::ALL.size, Game::ALL.map { |g| g[:slug] }.uniq.size
    assert_equal Game::ALL.size, Game::ALL.map { |g| g[:steam_app_id] }.uniq.size
  end
end
