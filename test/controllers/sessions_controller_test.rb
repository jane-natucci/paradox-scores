require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  SUMMARY = { "personaname" => "Tester", "avatarfull" => "http://example/avatar.jpg" }.freeze

  test "rejects a blank or unparseable profile URL" do
    post login_path, params: { profile_url: "not a steam url" }

    assert_redirected_to root_path
    assert_equal "Enter a valid Steam profile URL, vanity URL, or SteamID64.", flash[:alert]
    assert_nil session[:user_id]
  end

  test "logs in from a raw SteamID64 and redirects to a shareable result" do
    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "76500000000000003" }
      end
    end

    user = User.find_by(steam_id: "76500000000000003")
    assert_equal "Tester", user.display_name
    assert_equal user.id, session[:user_id]
    assert_in_delta Time.current, user.last_seen_at, 5.seconds, "calculating counts as coming by"

    result = Result.last
    assert_redirected_to result_path(result)
    assert_equal "Tester", result.display_name
    assert_equal user.score, result.score
    assert_equal [ [ result.id ] ], NotifyNewResultWorker.jobs.map { _1["args"] }, "a new calculation is pinged to my phone"
  end

  test "looking up my own profile calculates as usual but is never pinged" do
    owner_id = ApplicationController::OWNER_STEAM_IDS.first
    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: owner_id }
      end
    end

    assert_redirected_to result_path(Result.find_by!(steam_id: owner_id))
    assert_empty NotifyNewResultWorker.jobs
  end

  test "logs in from a /profiles/ URL" do
    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "https://steamcommunity.com/profiles/76500000000000004" }
      end
    end

    assert User.exists?(steam_id: "76500000000000004")
  end

  test "logs in from a vanity /id/ URL" do
    stub_module_method(Steam::User, :vanity_to_steamid, "76500000000000005") do
      stub_module_method(Steam::User, :summary, SUMMARY) do
        stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
          post login_path, params: { profile_url: "https://steamcommunity.com/id/tester" }
        end
      end
    end

    assert User.exists?(steam_id: "76500000000000005")
  end

  test "retries a transient Steam::JSONError (e.g. an Akamai edge deny) and succeeds" do
    call_count = 0
    flaky_summary = lambda do |*|
      call_count += 1
      raise Steam::JSONError if call_count < 3

      SUMMARY
    end

    without_sleep(SessionsController) do
      stub_module_method(Steam::User, :summary, flaky_summary) do
        stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
          post login_path, params: { profile_url: "76500000000000007" }
        end
      end
    end

    assert_equal 3, call_count
    assert User.exists?(steam_id: "76500000000000007")
    assert_redirected_to result_path(Result.last)
  end

  test "retries a raw Faraday::ConnectionFailed (e.g. an SSL connection reset) and succeeds" do
    # Regression test: a login on eu4.jane.berlin crashed live with an
    # unhandled Faraday::ConnectionFailed (wrapping Errno::ECONNRESET) from
    # a mid-request connection reset -- not one of steam-api's own
    # exception classes, so it was never being retried at all, and the
    # visitor saw a raw technical error instead of the same couple of
    # retries any other transient failure here gets.
    call_count = 0
    flaky_summary = lambda do |*|
      call_count += 1
      raise Faraday::ConnectionFailed, "Connection reset by peer - SSL_connect" if call_count < 3

      SUMMARY
    end

    without_sleep(SessionsController) do
      stub_module_method(Steam::User, :summary, flaky_summary) do
        stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
          post login_path, params: { profile_url: "76500000000000010" }
        end
      end
    end

    assert_equal 3, call_count
    assert User.exists?(steam_id: "76500000000000010")
    assert_redirected_to result_path(Result.last)
  end

  test "retries a transient Steam::SteamError resolving a vanity URL and succeeds" do
    call_count = 0
    flaky_vanity = lambda do |*|
      call_count += 1
      raise Steam::SteamError if call_count < 3

      "76500000000000009"
    end

    without_sleep(SessionsController) do
      stub_module_method(Steam::User, :vanity_to_steamid, flaky_vanity) do
        stub_module_method(Steam::User, :summary, SUMMARY) do
          stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
            post login_path, params: { profile_url: "https://steamcommunity.com/id/tester" }
          end
        end
      end
    end

    assert_equal 3, call_count
    assert User.exists?(steam_id: "76500000000000009")
  end

  test "fails fast on a private-profile Steam::SteamError instead of retrying" do
    call_count = 0

    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements, lambda { |*|
        call_count += 1
        raise Steam::SteamError
      }) do
        post login_path, params: { profile_url: "76500000000000010" }
      end
    end

    assert_equal 1, call_count # no retries -- this is never transient
    assert_redirected_to root_path
    assert_match(/Game details.*Public/, flash[:alert])
  end

  test "gives up after repeated Steam::JSONError and shows the friendly error" do
    without_sleep(SessionsController) do
      stub_module_method(Steam::User, :summary, ->(*) { raise Steam::JSONError }) do
        post login_path, params: { profile_url: "76500000000000008" }
      end
    end

    assert_redirected_to root_path
    assert_match(/Could not load that profile/, flash[:alert])
    assert_not User.exists?(steam_id: "76500000000000008")
  end

  test "logging in again with nothing new redirects to the existing latest result instead of creating a duplicate" do
    steam_id = "76500000000000009"
    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: steam_id }
      end
    end
    first_result = Result.last

    # Same profile, same (empty) achievement set -- logging in again with
    # nothing changed shouldn't create a second, identical Result.
    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: steam_id }
      end
    end

    assert_redirected_to result_path(first_result)
    assert_equal 1, Result.where(steam_id: steam_id, game: "vic3").count
    assert_equal [ [ first_result.id ] ], NotifyNewResultWorker.jobs.map { _1["args"] }, "the reused result isn't pinged again"
  end

  test "logging in again with a newly unlocked achievement creates a fresh result" do
    steam_id = "76500000000000010"
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_NEW", name: "New One", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: steam_id }
      end
    end
    first_result = Result.last

    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements,
        { "achievements" => [ { "apiname" => "ACH_NEW", "achieved" => 1, "unlocktime" => Time.current.to_i } ] }) do
        post login_path, params: { profile_url: steam_id }
      end
    end

    new_result = Result.last
    assert_not_equal first_result.id, new_result.id
    assert_redirected_to result_path(new_result)
    assert_equal [ achievement.id ], new_result.unlocked_snapshot.map { |a| Achievement.find_by(steam_api_name: a["steam_api_name"]).id }
  end

  test "logout clears the session" do
    user = User.create!(game: "vic3", steam_id: "76500000000000006", display_name: "Tester")
    stub_module_method(Steam::User, :summary, SUMMARY) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: user.steam_id }
      end
    end
    assert_equal user.id, session[:user_id]

    delete logout_path

    assert_redirected_to root_path
    assert_nil session[:user_id]
  end
end
