require "test_helper"

class FollowingTest < ActionDispatch::IntegrationTest
  setup do
    @me = make_user(SteamSignIn::STEAM_ID, "Me")
    @friend = make_user("76500000000000201", "Friend")
    @stranger = make_user("76500000000000202", "Stranger")
    @ach = achievement("ACH_F1", "Friend Feat")
    @other_ach = achievement("ACH_F2", "Stranger Feat")
  end

  def make_user(steam_id, name, game: "vic3")
    User.create!(game: game, steam_id: steam_id, display_name: name, score: 10,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")
  end

  def achievement(api_name, name)
    Achievement.create!(game: "vic3", steam_api_name: api_name, name: name, description: "d", global_percent: 5,
                        points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
  end

  # --- follow / unfollow ---

  test "following needs sign-in" do
    post follow_profile_path(@friend)

    assert_redirected_to steam_login_path(return_to: profile_path(@friend))
    assert_equal 0, Follow.count
  end

  test "follow and unfollow from a profile" do
    sign_in_through_steam

    get profile_path(@friend)
    assert_select "#follow button", text: "Follow"

    post follow_profile_path(@friend)
    assert_redirected_to profile_path(@friend)
    assert_equal [ @friend.id ], @me.followed_users.pluck(:id)

    get profile_path(@friend)
    assert_select "#follow button", text: "Unfollow"
    assert_select "#follow", text: /1 follower/

    delete follow_profile_path(@friend)
    assert_equal 0, Follow.count
  end

  test "signed out, a profile offers the Steam sign-in; your own profile offers the cockpit" do
    get profile_path(@friend)
    assert_select "#follow a[href*='/steam/login']", text: /Sign in through Steam to follow/

    sign_in_through_steam
    get profile_path(@me)
    assert_select "#follow a[href=?]", cockpit_path
    assert_select "#follow button", 0
  end

  test "you can't follow yourself, twice, or someone from another game" do
    sign_in_through_steam
    hoi = make_user("76500000000000203", "HoiPlayer", game: "hoi4")

    post follow_profile_path(@me)
    assert_equal 0, Follow.count

    post follow_profile_path(@friend)
    post follow_profile_path(@friend)
    assert_equal 1, Follow.count

    post follow_profile_path(hoi)
    assert_response :not_found
    assert_equal 1, Follow.count
  end

  test "at most 200 follows" do
    stub_const(Follow, :LIMIT, 1) do
      sign_in_through_steam
      post follow_profile_path(@friend)
      post follow_profile_path(@stranger)
      follow_redirect!

      assert_equal 1, Follow.count
      assert_match "up to 1 players", response.body
    end
  end

  test "signed in but no calculated score here: told to calculate first" do
    sign_in_through_steam(steam_id: "76561198000000999")

    post follow_profile_path(@friend)

    assert_redirected_to root_path
    assert_equal 0, Follow.count
  end

  # --- the timeline ---

  test "the cockpit timeline mixes followed players' unlocks and calculations, newest first, and nobody else's" do
    @me.follows.create!(followed: @friend)
    UserAchievement.create!(user: @friend, achievement: @ach, unlocked_at: 3.hours.ago)
    UserAchievement.create!(user: @stranger, achievement: @other_ach, unlocked_at: 1.hour.ago)
    friend_result = Result.snapshot(@friend)
    friend_result.update!(created_at: 2.hours.ago, score: 321)
    Result.snapshot(@stranger).update!(created_at: 30.minutes.ago, score: 999)
    sign_in_through_steam

    get cockpit_path

    assert_select "#timeline li", 2
    assert_select "#timeline li:first-child", text: /Friend.*calculated.*321/m
    assert_select "#timeline li:last-child", text: /Friend.*unlocked.*Friend Feat/m
    assert_select "#timeline a[href=?]", result_path(friend_result)
    assert_select "#timeline a[href=?]", achievement_path(@ach)
    assert_no_match "Stranger", css_select("#following").text
  end

  test "the timeline can show only unlocks or only calculations" do
    @me.follows.create!(followed: @friend)
    UserAchievement.create!(user: @friend, achievement: @ach, unlocked_at: 3.hours.ago)
    Result.snapshot(@friend)
    sign_in_through_steam

    get cockpit_path(feed: "unlocks")
    assert_select "#timeline li", 1
    assert_select "#timeline li", text: /unlocked/

    get cockpit_path(feed: "calculations")
    assert_select "#timeline li", 1
    assert_select "#timeline li", text: /calculated/
  end

  test "a followed player's newly tracked achievement shows in the timeline under Everything only" do
    @me.follows.create!(followed: @friend)
    @friend.tracked_achievements.create!(achievement: @ach)
    @stranger.tracked_achievements.create!(achievement: @other_ach)
    sign_in_through_steam

    get cockpit_path
    assert_select "#timeline li", 1
    assert_select "#timeline li", text: /Friend.*is going for.*Friend Feat/m

    get cockpit_path(feed: "unlocks")
    assert_select "#timeline li", 0
  end

  test "pre-rework calculations don't appear in the timeline" do
    @me.follows.create!(followed: @friend)
    Result.snapshot(@friend).update!(unlocked_snapshot: [ { "name" => "Old", "rarity_tier" => "blue", "points" => 50 } ])
    sign_in_through_steam

    get cockpit_path(feed: "calculations")

    assert_select "#timeline li", 0
  end

  test "an empty cockpit timeline says how to follow someone; unfollowing from the cockpit works" do
    sign_in_through_steam
    get cockpit_path
    assert_select "#following", text: /not following anyone yet/

    @me.follows.create!(followed: @friend)
    get cockpit_path
    assert_select "#following form[action=?]", follow_profile_path(@friend)

    delete follow_profile_path(@friend, from: "cockpit")
    assert_redirected_to cockpit_path
    assert_equal 0, Follow.count
  end

  # --- cockpit name -> latest calculation ---

  test "your name in the cockpit opens your latest calculation" do
    Result.snapshot(@me).update!(created_at: 5.days.ago)
    latest = Result.snapshot(@me)
    sign_in_through_steam

    get cockpit_path

    assert_select "a[href=?][title='Your latest calculation']", result_path(latest), text: /Me/
  end

  test "without any calculation the name is plain text" do
    sign_in_through_steam

    get cockpit_path

    assert_select "a[title='Your latest calculation']", 0
  end
end
