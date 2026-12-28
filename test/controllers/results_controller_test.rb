require "test_helper"

class ResultsControllerTest < ActionDispatch::IntegrationTest
  # Acting on a result (recalculate, suggest something harder) is open to whoever looked the profile up here
  # (log_in_as) or signed in through Steam as it (sign_in_as).
  def sign_in_as(steam_id, display_name:)
    sign_in_through_steam(steam_id: steam_id, name: display_name)
  end

  test "GET index lists every result for the current game, newest first, without requiring login" do
    older_user = User.create!(game: "vic3", steam_id: "76500000000000090", display_name: "Older2", score: 100,
                               recommended_achievement_ids: [], recommendations_source_hash: "x")
    newer_user = User.create!(game: "vic3", steam_id: "76500000000000091", display_name: "Newer2", score: 200,
                               recommended_achievement_ids: [], recommendations_source_hash: "x")
    older_result = Result.snapshot(older_user)
    older_result.update!(created_at: 1.hour.ago)
    newer_result = Result.snapshot(newer_user)

    get results_path

    assert_response :success
    assert_nil session[:user_id]
    assert_match "Older2", response.body
    assert_match "Newer2", response.body
    assert_operator response.body.index(result_path(newer_result)), :<, response.body.index(result_path(older_result))
  end

  test "GET index does not show another game's results" do
    other_game_user = User.create!(game: "hoi4", steam_id: "76500000000000092", display_name: "HOI4 Player", score: 100,
                                    recommended_achievement_ids: [], recommendations_source_hash: "x")
    Result.snapshot(other_game_user)

    get results_path

    assert_response :success
    assert_no_match "HOI4 Player", response.body
  end

  test "shows a result without requiring login" do
    user = User.create!(game: "vic3", steam_id: "76500000000000012", display_name: "Public Viewer", score: 3130,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_nil session[:user_id]
    assert_match "3130", response.body
    assert_match "Public Viewer", response.body
    assert_select "header a[href=?]", root_path, text: "Victoria 3 Achievement Score"
  end

  test "404s for an unknown result id" do
    get result_path(id: 999_999)

    assert_response :not_found
  end

  test "404s (does not redirect anywhere) for a result whose game isn't a real game slug" do
    user = User.create!(game: "vic3", steam_id: "76500000000000101", display_name: "Corrupt", score: 10,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    # Result#game has no DB/model-level constraint -- force an invalid
    # value directly (bypassing validations) to exercise the safety net
    # in ResultsController#show, not just the normal cross-game path.
    result.update_column(:game, "not_a_real_game")

    get result_path(result)

    assert_response :not_found
  end

  test "redirects to the correct subdomain for a result belonging to a different game" do
    hoi4_user = User.create!(game: "hoi4", steam_id: "76500000000000099", display_name: "HOI4 Result", score: 50,
                              recommended_achievement_ids: [], recommendations_source_hash: "x")
    hoi4_result = Result.snapshot(hoi4_user)

    get result_path(hoi4_result) # host is vic3.example.com by default, see test_helper.rb

    assert_redirected_to "https://hoi4.pdxscore.com#{result_path(hoi4_result)}"
  end

  test "shows the header avatar/name as a link to that user's profile, even to a logged-out visitor" do
    user = User.create!(game: "vic3", steam_id: "76500000000000093", display_name: "AnyViewer2", score: 100,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_select "a[href=?]", profile_path(user)
  end

  test "does not show the footer 'Achievement Wall' shortcut to a logged-out visitor" do
    user = User.create!(game: "vic3", steam_id: "76500000000000093a", display_name: "AnyViewer2a", score: 100,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_select "a", text: "Achievement Wall", count: 0
  end

  test "shows the footer 'Achievement Wall' shortcut to any logged-in visitor, pointing at their own profile" do
    steam_id = "76500000000000094"
    other_user = User.create!(game: "vic3", steam_id: "76500000000000095", display_name: "SomeoneElse", score: 100,
                               recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(other_user)
    log_in_as(steam_id, display_name: "Viewer")
    viewer = User.find_by(game: "vic3", steam_id: steam_id)

    get result_path(result)

    assert_response :success
    assert_select "a[href=?]", profile_path(viewer), text: "Achievement Wall"
  end

  test "does not offer to create a chain on a shared result page -- there's no current_user to attribute it to" do
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_ONE", name: "One", description: "d",
      global_percent: 50, points: 10, rarity_tier: "brown", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)
    user = User.create!(game: "vic3", steam_id: "76500000000000013", display_name: "Public Viewer", score: 10,
                         recommended_achievement_ids: [ achievement.id ], recommended_reason: "Because.", recommendations_source_hash: "x")
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_match achievement.name, response.body
    assert_no_match "Create a chain for these on achievements.jane.berlin", response.body
  end

  test "links a Result snapshot's recommended/unlocked achievements to this app's own achievement page" do
    # Result#recommended_achievements/#unlocked_achievements are OpenStructs
    # rebuilt from a frozen JSONB snapshot (see Result#achievement_snapshot)
    # -- unlike a live Achievement, they carry no real #id, only
    # steam_api_name, exercising achievement_page_path's lookup-by-name
    # fallback rather than its plain Achievement#id branch.
    recommended = Achievement.create!(game: "vic3", steam_api_name: "ACH_SNAP_REC", name: "Snap Recommended", description: "d",
      global_percent: 50, points: 10, rarity_tier: "brown", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)
    unlocked = Achievement.create!(game: "vic3", steam_api_name: "ACH_SNAP_UNLOCK", name: "Snap Unlocked", description: "d",
      global_percent: 50, points: 10, rarity_tier: "brown", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)
    user = User.create!(game: "vic3", steam_id: "76500000000000014", display_name: "Snapper", score: 10,
                         recommended_achievement_ids: [ recommended.id ], recommendations_source_hash: "x")
    UserAchievement.create!(user: user, achievement: unlocked, unlocked_at: Time.current)
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_select "a[href=?]", achievement_path(recommended)
    assert_select "a[href=?]", achievement_path(unlocked)
    assert_no_match "achievements.jane.berlin/achievement/", response.body
  end

  def log_in_as(steam_id, display_name:)
    stub_module_method(Steam::User, :summary, { "personaname" => display_name }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: steam_id }
      end
    end
  end

  test "shows a create-chain link to the result's own owner" do
    steam_id = "76500000000000054"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "ChainOwner", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_CHAIN", name: "Chain One", description: "d",
      global_percent: 3, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    user.update!(recommended_achievement_ids: [ achievement.id ])
    result = Result.snapshot(user)
    log_in_as(steam_id, display_name: "ChainOwner")

    get result_path(result)

    assert_response :success
    assert_match "Create a chain for these on achievements.jane.berlin", response.body
  end

  test "shows the button to the result's own owner when harder hasn't been requested yet" do
    locked_achievement("vic3")
    steam_id = "76500000000000034"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Waiting", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    log_in_as(steam_id, display_name: "Waiting")

    get result_path(result)

    assert_response :success
    assert_match "Suggest something harder", response.body
    assert_no_match "Something harder", response.body
  end

  test "does not show the button to a visitor who isn't logged in" do
    user = User.create!(game: "vic3", steam_id: "76500000000000038", display_name: "Waiting2", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_no_match "Suggest something harder", response.body
  end

  test "does not show the button to a different logged-in user" do
    owner = User.create!(game: "vic3", steam_id: "76500000000000039", display_name: "Owner", score: 0,
                          recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(owner)
    log_in_as("76500000000000044", display_name: "SomeoneElse")

    get result_path(result)

    assert_response :success
    assert_no_match "Suggest something harder", response.body
  end

  test "POST harder populates the result's harder achievements and redirects back to it" do
    steam_id = "76500000000000035"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Requester", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    # A brand new player's frontier floors at 0 (very_easy), so
    # harder_tier is "easy", one tier up (see SuggestHarderAchievement#harder_tier).
    Achievement.create!(game: "vic3", steam_api_name: "ACH_HARDER", name: "Harder One", description: "d",
      global_percent: 3, points: 10, rarity_tier: "red", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)
    result = Result.snapshot(user)
    sign_in_as(steam_id, display_name: "Requester")

    post harder_result_path(result)

    assert_redirected_to result_path(result)
    follow_redirect!
    assert_match "Something harder", response.body
    assert_match "Harder One", response.body
    assert_no_match "Suggest something harder", response.body
  end

  test "POST harder shows the 'nothing harder' message (not the button again) once the player is already at the top tier" do
    steam_id = "76500000000000037"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Maxed", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    top_tier = Achievement.create!(game: "vic3", steam_api_name: "ACH_TOP", name: "Top", description: "d",
      global_percent: 1, points: 155, rarity_tier: "violet", difficulty_points: 155, difficulty_tier: "insane", synced_at: Time.current)
    UserAchievement.create!(user: user, achievement: top_tier, unlocked_at: Time.current)
    # Something easy still locked, so this is "already at the hardest tier", not "unlocked everything".
    Achievement.create!(game: "vic3", steam_api_name: "ACH_EASY_LEFT", name: "Left", description: "d",
      global_percent: 50, points: 5, rarity_tier: "brown", difficulty_points: 5, difficulty_tier: "very_easy", synced_at: Time.current)
    result = Result.snapshot(user)
    sign_in_as(steam_id, display_name: "Maxed")

    post harder_result_path(result)
    follow_redirect!

    assert_response :success
    assert_match "hardest tier", response.body
    assert_no_match "Suggest something harder", response.body
  end

  test "POST harder is a no-op (not a 500) when the underlying user no longer exists" do
    steam_id = "76500000000000036"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Gone", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    sign_in_as(steam_id, display_name: "Gone")
    user.reload.destroy!

    post harder_result_path(result)

    assert_redirected_to result_path(result)
    assert_empty result.reload.harder_snapshot
  end

  test "POST harder sends a visitor who has looked nothing up to the front page and changes nothing" do
    owner = User.create!(game: "vic3", steam_id: "76500000000000045", display_name: "Owner2", score: 0,
                          recommended_achievement_ids: [], recommendations_source_hash: "x")
    Achievement.create!(game: "vic3", steam_api_name: "ACH_HARDER_2", name: "Harder Two", description: "d",
      global_percent: 3, points: 60, rarity_tier: "red", difficulty_points: 39, difficulty_tier: "medium", synced_at: Time.current)
    result = Result.snapshot(owner)

    post harder_result_path(result)

    assert_redirected_to root_path
    assert_empty result.reload.harder_snapshot
    assert_nil result.reload.harder_reason
  end

  test "POST harder is a no-op when a different logged-in user tries to trigger it" do
    owner = User.create!(game: "vic3", steam_id: "76500000000000046", display_name: "Owner3", score: 0,
                          recommended_achievement_ids: [], recommendations_source_hash: "x")
    Achievement.create!(game: "vic3", steam_api_name: "ACH_HARDER_3", name: "Harder Three", description: "d",
      global_percent: 3, points: 60, rarity_tier: "red", difficulty_points: 39, difficulty_tier: "medium", synced_at: Time.current)
    result = Result.snapshot(owner)
    sign_in_as("76500000000000047", display_name: "SomeoneElse2")

    post harder_result_path(result)

    assert_redirected_to result_path(result)
    assert_empty result.reload.harder_snapshot
  end

  test "POST harder is a no-op for the same real steam_id's OTHER-game result -- current_user_owns_result? checks game too" do
    steam_id = "76500000000000100"
    hoi4_user = User.create!(game: "hoi4", steam_id: steam_id, display_name: "SamePersonHOI4", score: 0,
                              recommended_achievement_ids: [], recommendations_source_hash: "x")
    Achievement.create!(game: "hoi4", steam_api_name: "ACH_HARDER_HOI4", name: "Harder HOI4", description: "d",
      global_percent: 3, points: 60, rarity_tier: "red", difficulty_points: 39, difficulty_tier: "medium", synced_at: Time.current)
    hoi4_result = Result.snapshot(hoi4_user)
    # Same steam_id, but a separate vic3 User row/session (see User's
    # uniqueness on [game, steam_id]) -- host stays vic3.example.com.
    User.create!(game: "vic3", steam_id: steam_id, display_name: "SamePersonVic3", score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")
    sign_in_as(steam_id, display_name: "SamePersonVic3")

    post harder_result_path(hoi4_result)

    assert_empty hoi4_result.reload.harder_snapshot
  end

  test "hides Request recalculation when nothing has changed since this result" do
    # log_in_as must come first -- it runs a real (stubbed-empty) Steam
    # sync, which deletes any UserAchievement not in that sync's result
    # (see SyncUserSteamAchievements#call). Unlocking the achievement
    # afterwards, directly, avoids that sync wiping it back out.
    steam_id = "76500000000000096"
    log_in_as(steam_id, display_name: "Steady")
    user = User.find_by!(game: "vic3", steam_id: steam_id)
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_STABLE", name: "Stable", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: Time.current)
    result = Result.snapshot(user)

    get result_path(result)

    assert_response :success
    assert_no_match "Request recalculation", response.body
  end

  test "shows Request recalculation once the player has unlocked something new since this result" do
    steam_id = "76500000000000097"
    log_in_as(steam_id, display_name: "Improved")
    user = User.find_by!(game: "vic3", steam_id: steam_id)
    result = Result.snapshot(user)
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_GAINED", name: "Gained", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: Time.current)

    get result_path(result)

    assert_response :success
    assert_match "Request recalculation", response.body
  end

  test "POST recalculate reuses the existing result instead of creating a duplicate when nothing changed" do
    steam_id = "76500000000000098"
    log_in_as(steam_id, display_name: "NoChange")
    sign_in_as(steam_id, display_name: "NoChange")
    user = User.find_by!(game: "vic3", steam_id: steam_id)
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_SAME", name: "Same", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    UserAchievement.create!(user: user, achievement: achievement, unlocked_at: Time.current)
    result = Result.snapshot(user)
    Sidekiq::Worker.clear_all # the lookup above was a calculation of its own

    stub_module_method(Steam::UserStats, :player_achievements,
      { "achievements" => [ { "apiname" => "ACH_SAME", "achieved" => 1, "unlocktime" => Time.current.to_i } ] }) do
      assert_no_difference "Result.count" do
        post recalculate_result_path(result)
      end
    end

    assert_redirected_to result_path(result)
    assert_empty NotifyNewResultWorker.jobs
    assert_in_delta Time.current, user.reload.last_seen_at, 5.seconds, "recalculating counts as coming by"
  end

  test "POST recalculate re-syncs achievements and redirects to a fresh result" do
    steam_id = "76500000000000048"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Stale", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_NEW", name: "New One", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    sign_in_as(steam_id, display_name: "Stale")

    stub_module_method(Steam::UserStats, :player_achievements,
      { "achievements" => [ { "apiname" => "ACH_NEW", "achieved" => 1, "unlocktime" => Time.current.to_i } ] }) do
      post recalculate_result_path(result)
    end

    new_result = Result.last
    assert_redirected_to result_path(new_result)
    assert_not_equal result.id, new_result.id
    assert_equal [ achievement.id ], user.reload.achievement_ids
    assert_equal 19, user.score
    assert_equal [ [ new_result.id ] ], NotifyNewResultWorker.jobs.map { _1["args"] }
  end

  test "POST recalculate sends a visitor who has looked nothing up to the front page and changes nothing" do
    steam_id = "76500000000000049"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Anyone", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    post recalculate_result_path(result)

    assert_redirected_to root_path
    assert_match(/Look up your Steam profile/, flash[:alert])
    assert_equal 1, Result.count
  end

  test "POST recalculate is refused for somebody who only looked up a different profile" do
    owner = User.create!(game: "vic3", steam_id: "76500000000000120", display_name: "Owner5", score: 0,
                          recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(owner)
    log_in_as("76500000000000121", display_name: "Other5")
    count_before = Result.count

    post recalculate_result_path(result)

    assert_redirected_to result_path(result)
    assert_match(/Only the player/, flash[:alert])
    assert_equal count_before, Result.count
  end

  test "POST recalculate is a no-op when a different logged-in user tries to trigger it" do
    owner = User.create!(game: "vic3", steam_id: "76500000000000052", display_name: "Owner4", score: 0,
                          recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(owner)
    sign_in_as("76500000000000053", display_name: "SomeoneElse3")
    count_before = Result.count

    post recalculate_result_path(result)

    assert_redirected_to result_path(result)
    assert_equal count_before, Result.count
  end

  test "POST recalculate shows a friendly message when the profile's Game details isn't public" do
    steam_id = "76500000000000050"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Private", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    sign_in_as(steam_id, display_name: "Private")

    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { raise Steam::SteamError }) do
      post recalculate_result_path(result)
    end

    assert_redirected_to result_path(result)
    assert_match(/Game details.*Public/, flash[:alert])
  end

  test "POST recalculate is a no-op (not a 500) when the underlying user no longer exists" do
    steam_id = "76500000000000051"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Gone2", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    sign_in_as(steam_id, display_name: "Gone2")
    user.reload.destroy!
    count_before = Result.count

    post recalculate_result_path(result)

    assert_redirected_to result_path(result)
    assert_equal count_before, Result.count
  end

  test "a pasted profile URL is enough to recalculate and to ask for something harder" do
    steam_id = "76500000000000110"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "ClaimOnly", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_CLAIM", name: "Claim", description: "d",
      global_percent: 5, points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
    Achievement.create!(game: "vic3", steam_api_name: "ACH_CLAIM_HARDER", name: "Claim Harder", description: "d",
      global_percent: 3, points: 60, rarity_tier: "red", difficulty_points: 39, difficulty_tier: "medium", synced_at: Time.current)
    log_in_as(steam_id, display_name: "ClaimOnly")

    stub_module_method(Steam::UserStats, :player_achievements,
      { "achievements" => [ { "apiname" => "ACH_CLAIM", "achieved" => 1, "unlocktime" => Time.current.to_i } ] }) do
      post recalculate_result_path(result)
    end
    fresh = Result.last
    assert_redirected_to result_path(fresh)
    assert_not_equal result.id, fresh.id
    assert_equal 19, user.reload.score

    post harder_result_path(fresh)
    assert_redirected_to result_path(fresh)
    assert_not_nil fresh.reload.harder_reason # it ran: either a suggestion or "nothing harder left"
  end

  test "POST harder and recalculate are refused for somebody who only looked up a different profile" do
    owner = User.create!(game: "vic3", steam_id: "76500000000000130", display_name: "Owner6", score: 0,
                          recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(owner)
    log_in_as("76500000000000131", display_name: "Other6")
    count_before = Result.count

    post harder_result_path(result)
    assert_redirected_to result_path(result)
    post recalculate_result_path(result)
    assert_redirected_to result_path(result)

    assert_equal count_before, Result.count
    assert_empty result.reload.harder_snapshot
  end

  test "signing in through Steam alone (no pasted URL) shows the owner their buttons" do
    locked_achievement("vic3")
    steam_id = "76500000000000111"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "SteamOnly", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)
    sign_in_as(steam_id, display_name: "SteamOnly")

    get result_path(result)

    assert_match "Suggest something harder", response.body
  end

  test "GET index leaves out obsolete pre-rework results but they still open directly" do
    user = User.create!(game: "vic3", steam_id: "76500000000000120", display_name: "OldTimer", score: 3130,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    old = Result.snapshot(user)
    old.update!(unlocked_count: 141, unlocked_snapshot: [ { "name" => "Old", "rarity_tier" => "blue", "points" => 50 } ])

    get results_path
    assert_no_match result_path(old), response.body

    get result_path(old)
    assert_response :success
  end

  test "no harder button when everything below the hardest tier is unlocked, or the harder tier has nothing left" do
    steam_id = "76500000000000099"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Nearly Done", score: 0,
                        recommended_achievement_ids: [], recommendations_source_hash: "x")
    tier_achievement = lambda do |name, tier|
      Achievement.create!(game: "vic3", steam_api_name: name, name: name, description: "d", global_percent: 1, points: 10,
        rarity_tier: "red", difficulty_points: 10, difficulty_tier: tier, synced_at: Time.current)
    end
    log_in_as(steam_id, display_name: "Nearly Done") # first: signing in syncs from a stubbed, empty Steam profile
    3.times { |i| UserAchievement.create!(user: user, achievement: tier_achievement.call("ACH_DONE_HARD_#{i}", "very_hard"), unlocked_at: Time.current) }
    tier_achievement.call("ACH_LEFT_INSANE", "insane")

    get result_path(Result.snapshot(user))
    assert_no_match "Suggest something harder", response.body, "only the hardest tier is left"

    easy = tier_achievement.call("ACH_LEFT_EASY", "easy")
    get result_path(Result.snapshot(user))
    assert_match "Suggest something harder", response.body, "an easy one is left, and the harder tier (insane) has one"

    Achievement.find_by(steam_api_name: "ACH_LEFT_INSANE").then { |insane| UserAchievement.create!(user: user, achievement: insane, unlocked_at: Time.current) }
    get result_path(Result.snapshot(user.reload))
    assert_no_match "Suggest something harder", response.body, "the harder tier (insane) is done, only #{easy.name} is left"
  end

  private

  # Something still locked in a new player's harder tier (easy), so the "Suggest something harder" button has a reason to show.
  def locked_achievement(game)
    Achievement.create!(game: game, steam_api_name: "ACH_STILL_LOCKED", name: "Still Locked", description: "d", global_percent: 50,
      points: 10, rarity_tier: "brown", difficulty_points: 10, difficulty_tier: "easy", synced_at: Time.current)
  end
end
