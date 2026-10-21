require "test_helper"

class SyncUserPlaytimeTest < ActiveSupport::TestCase
  setup do
    SyncUserPlaytime.enabled = true
    @user = User.create!(game: "hoi4", steam_id: "76500000000000301", display_name: "Player")
    @app_id = Game.find_by_slug!("hoi4")[:steam_app_id]
  end

  teardown { SyncUserPlaytime.enabled = false }

  def sync(response)
    stub_module_method(Steam::Player, :owned_games, response) { SyncUserPlaytime.call(@user) }
  end

  test "stores the minutes Steam lists for this user's game, not another game's" do
    sync("game_count" => 2, "games" => [ { "appid" => 999, "playtime_forever" => 5 }, { "appid" => @app_id, "playtime_forever" => 61_234 } ])

    assert_equal 61_234, @user.reload.playtime_minutes
  end

  test "zero minutes is a real answer" do
    sync("games" => [ { "appid" => @app_id, "playtime_forever" => 0 } ])

    assert_equal 0, @user.reload.playtime_minutes
  end

  test "a private profile (no list) or a game missing from the list leaves what was there" do
    @user.update!(playtime_minutes: 100)

    sync({})
    sync("game_count" => 1, "games" => [ { "appid" => 1, "playtime_forever" => 9 } ])

    assert_equal 100, @user.reload.playtime_minutes
  end

  test "a Steam failure is swallowed so it can never break a sync" do
    @user.update!(playtime_minutes: 100)

    assert_nothing_raised { sync(-> { raise Faraday::ConnectionFailed, "reset" }) }
    assert_equal 100, @user.reload.playtime_minutes
  end

  test "does nothing while switched off" do
    SyncUserPlaytime.enabled = false

    sync("games" => [ { "appid" => @app_id, "playtime_forever" => 600 } ])

    assert_nil @user.reload.playtime_minutes
  end

  test "SyncUserSteamAchievements ends by syncing the playtime" do
    called = nil
    stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
      stub_module_method(SyncUserPlaytime, :call, ->(user) { called = user }) do
        SyncUserSteamAchievements.call(@user)
      end
    end

    assert_equal @user, called
  end
end
