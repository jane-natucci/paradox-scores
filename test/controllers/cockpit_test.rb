require "test_helper"

class CockpitTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(game: "vic3", steam_id: SteamSignIn::STEAM_ID, display_name: "Pilot", score: 120,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    @easy = achievement("ACH_EASY", "Easy One")
    @hard = achievement("ACH_HARD", "Hard One")
  end

  def achievement(api_name, name, game: "vic3")
    Achievement.create!(game: game, steam_api_name: api_name, name: name, description: "d", global_percent: 5,
                        points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
  end

  # --- the cockpit ---

  test "signed out: sent to Steam's sign-in and back to the cockpit" do
    get cockpit_path

    assert_response :see_other
    assert_redirected_to steam_login_path(return_to: cockpit_path)
  end

  test "signed in but never calculated a score here: a prompt, no data" do
    sign_in_through_steam(steam_id: "76561198000000777")

    get cockpit_path

    assert_response :success
    assert_select "#pace", 0
    assert_select "a[href=?]", root_path, text: /Calculate your score/
  end

  test "lists your previous calculations, newest first, with the change from the one before" do
    Result.snapshot(@user).update!(created_at: 3.days.ago, score: 100)
    Result.snapshot(@user).update!(created_at: 1.day.ago, score: 130)
    sign_in_through_steam

    get cockpit_path

    assert_response :success
    assert_select "#calculations li", 2
    assert_select "#calculations li:first-child", text: /130.*\+30/m
    assert_select "#calculations li:last-child", text: /100/
  end

  test "leaves out calculations from before the scoring rework (no difficulty in the snapshot)" do
    Result.snapshot(@user).update!(created_at: 2.days.ago, score: 130)
    old = Result.snapshot(@user)
    old.update!(created_at: 9.days.ago, score: 3130, unlocked_snapshot: [ { "name" => "Old", "rarity_tier" => "blue", "points" => 50 } ])
    sign_in_through_steam

    get cockpit_path

    assert_select "#calculations li", 1
    assert_select "#calculations li", text: /130/
    assert_select "#calculations a[href=?]", result_path(old), 0
  end

  test "also leaves out the very first results: unlocks counted, but no unlock snapshot at all" do
    Result.snapshot(@user).update!(created_at: 2.days.ago, score: 130)
    first_format = Result.snapshot(@user)
    first_format.update!(created_at: 9.days.ago, score: 3130, unlocked_count: 141, unlocked_snapshot: [])
    sign_in_through_steam

    get cockpit_path

    assert_select "#calculations li", 1
    assert_select "#calculations a[href=?]", result_path(first_format), 0
  end

  test "a calculation with nothing unlocked yet is current, not obsolete" do
    Result.snapshot(@user)
    sign_in_through_steam

    get cockpit_path

    assert_select "#calculations li", 1
  end

  test "doesn't show other players' calculations" do
    other = User.create!(game: "vic3", steam_id: "76500000000000555", display_name: "Stranger", score: 9,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    Result.snapshot(other)
    sign_in_through_steam

    get cockpit_path

    assert_select "#calculations li", 0
    assert_no_match "Stranger", response.body
  end

  test "the pace chart draws you against the median and top 10% of active players, with no names" do
    Rails.cache.clear
    monday = Time.current.utc.beginning_of_week
    five = (1..5).map { |n| achievement("ACH_B#{n}", "B#{n}") }
    others = (1..3).map do |n|
      User.create!(game: "vic3", steam_id: "7650000000000010#{n}", display_name: "Rival#{n}", score: 1,
                   recommended_achievement_ids: [], recommendations_source_hash: "x")
    end
    # Last week: you 1; the others 1, 2 and 5 (median 2).
    UserAchievement.create!(user: @user, achievement: @easy, unlocked_at: monday - 3.days)
    others.zip([ 1, 2, 5 ]).each do |other, count|
      five.first(count).each { |a| UserAchievement.create!(user: other, achievement: a, unlocked_at: monday - 3.days) }
    end
    sign_in_through_steam

    get cockpit_path

    assert_response :success
    assert_select "svg polyline", 3
    assert_select "#pace svg circle", 26
    assert_select "#pace svg circle title", text: /you 1, median 1.5, top 10% 4.1 \(4 active players\)/
    assert_no_match "Rival1", response.body
  end

  test "the monthly view has 12 points" do
    sign_in_through_steam

    get cockpit_path(per: "month")

    assert_select "#pace svg circle", 12
  end

  test "an unknown period falls back to weekly" do
    sign_in_through_steam

    get cockpit_path(per: "decade; drop table")

    assert_select "#pace svg circle", 26
  end

  # --- tracking ---

  test "tracking needs sign-in" do
    post track_achievement_path(@hard)

    assert_redirected_to steam_login_path(return_to: achievement_path(@hard))
    assert_equal 0, TrackedAchievement.count
  end

  test "track and untrack from the achievement page; it shows on your public profile and in the cockpit" do
    sign_in_through_steam

    get achievement_path(@hard)
    assert_select "#track button", text: /Track this achievement/

    post track_achievement_path(@hard)
    assert_redirected_to achievement_path(@hard)
    assert_equal [ @hard.id ], @user.tracked_achievements.pluck(:achievement_id)

    get achievement_path(@hard)
    assert_select "#track button", text: /Stop tracking/

    get profile_path(@user)
    assert_select "#focus", text: /Currently focused on.*Hard One/m

    get cockpit_path
    assert_select "#focus", text: /Hard One/

    delete track_achievement_path(@hard, from: "cockpit")
    assert_redirected_to cockpit_path
    assert_equal 0, TrackedAchievement.count

    get profile_path(@user)
    assert_select "#focus", 0
  end

  test "at most three at a time" do
    extras = (1..3).map { |n| achievement("ACH_X#{n}", "Extra#{n}") }
    sign_in_through_steam
    extras.each { |a| post track_achievement_path(a) }

    post track_achievement_path(@hard)

    assert_equal 3, TrackedAchievement.count
    follow_redirect!
    assert_match "up to 3", response.body
  end

  test "an achievement you've already unlocked can't be tracked" do
    UserAchievement.create!(user: @user, achievement: @easy, unlocked_at: 1.day.ago)
    sign_in_through_steam

    post track_achievement_path(@easy)

    assert_equal 0, TrackedAchievement.count
    get achievement_path(@easy)
    assert_select "#track button", 0
    assert_select "#track", text: /You've unlocked this one/
  end

  test "an achievement from another game is not found" do
    other_game = achievement("ACH_HOI", "Hoi One", game: "hoi4")
    sign_in_through_steam

    post track_achievement_path(other_game)

    assert_response :not_found
  end

  test "you can't remove someone else's tracked achievement" do
    other = User.create!(game: "vic3", steam_id: "76500000000000666", display_name: "Other", score: 1,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    other.tracked_achievements.create!(achievement: @hard)
    sign_in_through_steam

    delete track_achievement_path(@hard)

    assert_equal 1, TrackedAchievement.count
  end

  test "signed in without a calculated score: told to calculate first" do
    sign_in_through_steam(steam_id: "76561198000000778")

    post track_achievement_path(@hard)

    assert_redirected_to root_path
    assert_equal 0, TrackedAchievement.count
  end

  test "the header links to the cockpit" do
    get leaderboard_path

    assert_select "header a[href=?]", cockpit_path, text: "Cockpit"
  end

  test "hovering over a gated link (a prefetch) leaves no message behind for the next page" do
    [ cockpit_path, new_bug_report_path ].each do |path|
      get path, headers: { "X-Sec-Purpose" => "prefetch" } # what Turbo sends when the pointer is over a link
      assert_response :no_content
      assert_nil flash[:alert]
    end

    get news_index_path
    assert_no_match(/Sign in through Steam to/, response.body)
  end

  test "the browser's own prefetch is declined the same way" do
    get cockpit_path, headers: { "Sec-Purpose" => "prefetch;prerender" }

    assert_response :no_content
    assert_nil flash[:alert]
  end

  test "a real click on the cockpit link, signed out, still sends the visitor to Steam with the message" do
    get cockpit_path

    assert_redirected_to steam_login_path(return_to: cockpit_path)
    assert_equal "Sign in through Steam to open your cockpit.", flash[:alert]
  end

  test "prefetching the Steam sign-in link doesn't touch the session or go to Steam" do
    get steam_login_path(return_to: cockpit_path), headers: { "X-Sec-Purpose" => "prefetch" }

    assert_response :no_content
    assert_nil session[:steam_return_to]
  end

  test "the header's Cockpit link asks Turbo not to prefetch it" do
    get leaderboard_path

    assert_select %(a[href="#{cockpit_path}"][data-turbo-prefetch="false"])
  end
end
