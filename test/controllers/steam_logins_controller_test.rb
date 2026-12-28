require "test_helper"

class SteamLoginsControllerTest < ActionDispatch::IntegrationTest
  test "sends you to Steam, asking to come back to this game site's callback" do
    get steam_login_path(return_to: "/news/1")

    assert_response :redirect
    assert_match %r{\Ahttps://steamcommunity\.com/openid/login\?}, response.location
    assert_includes CGI.unescape(response.location), "openid.return_to=http://vic3.example.com/steam/callback"
  end

  test "a callback Steam vouches for signs you in with your Steam name, and goes back where you were" do
    sign_in_through_steam(name: "Tester", return_to: "/news/7")

    assert_redirected_to "/news/7"
    assert_equal({ "id" => STEAM_ID, "name" => "Tester", "avatar" => "https://avatars.steamstatic.com/abc_full.jpg" }, session[:verified_steam])
  end

  test "signing in through Steam counts as coming by, for the player's own entry on this game's site" do
    user = User.create!(game: "vic3", steam_id: STEAM_ID, display_name: "Tester", score: 0,
                        recommended_achievement_ids: [], recommendations_source_hash: "x")

    sign_in_through_steam(name: "Tester", return_to: "/news/7")

    assert_in_delta Time.current, user.reload.last_seen_at, 5.seconds
  end

  test "a callback Steam doesn't vouch for signs nobody in" do
    stub_module_method(SteamOpenid, :verify_steam_id, nil) do
      get steam_callback_path, params: { "openid.return_to" => "http://vic3.example.com#{steam_callback_path}" }
    end

    assert_redirected_to news_index_path
    assert_equal "Steam didn't confirm that sign-in. Try again.", flash[:alert]
    assert_nil session[:verified_steam]
  end

  test "a response meant for another address isn't even sent to Steam for checking" do
    stub_module_method(SteamOpenid, :verify_steam_id, ->(_params) { flunk "should not ask Steam" }) do
      get steam_callback_path, params: { "openid.return_to" => "https://evil.example/steam/callback" }
    end

    assert_redirected_to news_index_path
    assert_nil session[:verified_steam]
  end

  test "never sends you off-site after sign-in" do
    sign_in_through_steam(return_to: "//evil.example/x")

    assert_redirected_to news_index_path
  end

  test "an avatar that isn't on Steam's image host is dropped" do
    sign_in_through_steam(avatar: "https://evil.example/a.png")

    assert_nil session[:verified_steam]["avatar"]
  end

  test "if Steam's profile can't be read you still sign in, as 'Steam user'" do
    stub_module_method(SteamOpenid, :verify_steam_id, STEAM_ID) do
      stub_module_method(Steam::User, :summary, ->(*) { raise Steam::SteamError, "down" }) do
        get steam_callback_path, params: { "openid.return_to" => "http://vic3.example.com#{steam_callback_path}" }
      end
    end

    assert_equal "Steam user", session[:verified_steam]["name"]
  end

  test "signing in keeps an existing profile-URL session, and signing out only ends the Steam one" do
    user = User.create!(game: "vic3", steam_id: "76500000000000009", display_name: "Looker", score: 1,
                        recommended_achievement_ids: [], recommendations_source_hash: "x")
    stub_module_method(Steam::User, :summary, { "personaname" => "Looker", "avatarfull" => "http://example/a.jpg" }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "76500000000000009" }
      end
    end
    assert_equal user.id, session[:user_id]

    sign_in_through_steam
    assert_equal user.id, session[:user_id]

    delete steam_logout_path
    assert_nil session[:verified_steam]
    assert_equal user.id, session[:user_id]
  end

  # --- the sign-in log, and the ping for somebody new ---

  test "a sign-in is logged with the Steam id and game, and a first-time stranger is pinged to my phone" do
    assert_difference "SteamLogin.count", 1 do
      sign_in_through_steam
    end

    login = SteamLogin.last
    assert_equal [ STEAM_ID, "vic3" ], [ login.steam_id, login.game ]
    assert_equal 1, NotifyNewSignInWorker.jobs.size
    assert_equal [ "vic3" ], NotifyNewSignInWorker.jobs.last["args"]
  end

  test "signing in again is logged but not announced again" do
    sign_in_through_steam
    Sidekiq::Worker.clear_all

    assert_difference "SteamLogin.count", 1 do
      sign_in_through_steam
    end

    assert_empty NotifyNewSignInWorker.jobs
  end

  test "my own sign-ins are logged but never pinged" do
    sign_in_through_steam(steam_id: OWNER_ID)

    assert_equal 1, SteamLogin.where(steam_id: OWNER_ID).count
    assert_empty NotifyNewSignInWorker.jobs
  end

  test "a failure to log the sign-in doesn't stop the sign-in" do
    stub_module_method(SteamLogin, :record, ->(**) { raise ActiveRecord::StatementInvalid, "boom" }) do
      sign_in_through_steam(return_to: "/news/7")
    end

    assert_redirected_to "/news/7"
    assert_equal STEAM_ID, session[:verified_steam]["id"]
  end
end

class NotifyNewSignInWorkerTest < ActiveSupport::TestCase
  test "sends generic text naming only the game" do
    sent = nil
    stub_module_method(Ntfy, :configured?, true) do
      stub_module_method(Ntfy, :publish, ->(title:, message:) { sent = [ title, message ] }) do
        NotifyNewSignInWorker.new.perform("eu4")
      end
    end

    assert_equal [ "🔑 New sign-in", "Someone signed in through Steam on EU4" ], sent
  end

  test "does nothing when ntfy isn't set up" do
    stub_module_method(Ntfy, :configured?, false) do
      stub_module_method(Ntfy, :publish, ->(**) { flunk "should not publish" }) do
        NotifyNewSignInWorker.new.perform("eu4")
      end
    end
  end
end
