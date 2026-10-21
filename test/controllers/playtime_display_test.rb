require "test_helper"

class PlaytimeDisplayTest < ActionDispatch::IntegrationTest
  def user(playtime: nil, steam_id: "76500000000000311")
    User.create!(game: "vic3", steam_id: steam_id, display_name: "Hours", score: 100, playtime_minutes: playtime,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")
  end

  test "a new result snapshots the hours and shows them right after the tier" do
    result = Result.snapshot(user(playtime: 74_100))

    get result_path(result)

    assert_equal 74_100, result.playtime_minutes
    assert_select "#playtime", text: "1,235 h played"
    assert_select "p", text: /Bronze tier\s+·\s+1,235 h played/m
  end

  test "an older result without the snapshot shows what Steam says now for its owner" do
    player = user(playtime: 6_000)
    result = Result.snapshot(player)
    result.update_column(:playtime_minutes, nil)

    get result_path(result)

    assert_select "#playtime", text: "100 h played"
  end

  test "nothing shows when Steam never said" do
    get result_path(Result.snapshot(user))

    assert_select "#playtime", 0
  end

  test "the snapshot stays as it was when the player's hours change later" do
    player = user(playtime: 600)
    result = Result.snapshot(player)
    player.update!(playtime_minutes: 6_000)

    get result_path(result)

    assert_select "#playtime", text: "10 h played"
  end

  test "the profile shows the hours after the tier" do
    get profile_path(user(playtime: 90))

    assert_select "#playtime", text: "2 h played"
  end

  test "labels: under an hour, rounded hours with a thousands separator, nothing for zero or unknown" do
    helper = ApplicationController.helpers
    assert_equal "under 1 h played", helper.playtime_label(10)
    assert_equal "2 h played", helper.playtime_label(90)
    assert_equal "12,345 h played", helper.playtime_label(12_345 * 60)
    assert_nil helper.playtime_label(0)
    assert_nil helper.playtime_label(nil)
  end
end
