require "test_helper"

# The owner of a profile picks how their Achievement Wall shows: every
# achievement (locked ones grayed out) or only the ones they've unlocked.
# The choice is saved on their user, so every visitor sees it their way.
class WallToggleTest < ActionDispatch::IntegrationTest
  setup do
    @me = make_user(SteamSignIn::STEAM_ID, "Me")
    @other = make_user("76500000000000301", "Other")
    @got = achievement("ACH_W1", "Got It")
    @missing = achievement("ACH_W2", "Not Yet")
    @me.user_achievements.create!(achievement: @got, unlocked_at: 2.days.ago)
  end

  def make_user(steam_id, name)
    User.create!(game: "vic3", steam_id: steam_id, display_name: name, score: 10,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")
  end

  def achievement(api_name, name)
    Achievement.create!(game: "vic3", steam_api_name: api_name, name: name, description: "d", global_percent: 5,
                        points: 19, rarity_tier: "green", difficulty_points: 19, difficulty_tier: "medium", synced_at: Time.current)
  end

  def wall_names
    css_select("#achievement-wall .achievement-tooltip p.font-medium").map { _1.text.strip }
  end

  test "by default the wall shows every achievement" do
    get profile_path(@me)

    assert_equal [ "Got It", "Not Yet" ].sort, wall_names.sort
  end

  test "the owner switches to unlocked only, and every visitor then sees it that way" do
    sign_in_through_steam
    get profile_path(@me)
    assert_select "#wall-toggle button", text: "Toggle unlocked"

    patch profile_wall_path(@me), params: { show: "unlocked" }
    assert_redirected_to profile_path(@me, anchor: "achievement-wall")
    assert @me.reload.wall_unlocked_only

    get profile_path(@me)
    assert_equal [ "Got It" ], wall_names
    assert_select "#wall-toggle button", text: "Toggle all"

    reset!
    host! "vic3.example.com"
    get profile_path(@me)
    assert_equal [ "Got It" ], wall_names
    assert_select "#wall-toggle", 0
  end

  test "switching back shows every achievement again" do
    @me.update!(wall_unlocked_only: true)
    sign_in_through_steam

    patch profile_wall_path(@me), params: { show: "all" }

    assert_not @me.reload.wall_unlocked_only
    get profile_path(@me)
    assert_equal [ "Got It", "Not Yet" ].sort, wall_names.sort
  end

  test "the unlock history below the wall is the same either way" do
    @me.update!(wall_unlocked_only: true)

    get profile_path(@me)

    assert_match "Got It", response.body
    assert_no_match "Not Yet", response.body
  end

  test "visitors and other players get no toggle and can't change someone else's wall" do
    get profile_path(@me)
    assert_select "#wall-toggle", 0

    patch profile_wall_path(@me), params: { show: "unlocked" }
    assert_redirected_to steam_login_path(return_to: profile_path(@me))

    sign_in_through_steam
    get profile_path(@other)
    assert_select "#wall-toggle", 0

    patch profile_wall_path(@other), params: { show: "unlocked" }
    assert_response :not_found
    assert_not @other.reload.wall_unlocked_only
  end

  test "an unlocked-only wall with nothing unlocked says so instead of showing an empty grid" do
    @other.update!(wall_unlocked_only: true)

    get profile_path(@other)

    assert_equal [], wall_names
    assert_select "#achievement-wall", text: /No achievements unlocked yet/
  end
end
