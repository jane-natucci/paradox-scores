require "test_helper"

class BackfillEu4ResultsTest < ActiveSupport::TestCase
  test "dry run only counts, does not sync or create results" do
    User.create!(game: "eu4", steam_id: "76500000000000400", display_name: "NeverSynced", score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")

    stats = BackfillEu4Results.call(dry_run: true)

    assert_equal 1, stats[:attempted]
    assert_equal 0, Result.count
  end

  test "syncs and snapshots a never-synced user, backdating the result to when they first tried to log in" do
    user = User.create!(game: "eu4", steam_id: "76500000000000401", display_name: "NeverSynced2", score: 0,
                         created_at: 3.days.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")

    stats = stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
      BackfillEu4Results.call(dry_run: false)
    end

    assert_equal 1, stats[:succeeded]
    assert_equal 0, stats[:failed_private_profile]
    user.reload
    assert_not_nil user.synced_at
    result = Result.find_by(steam_id: user.steam_id, game: "eu4")
    assert_not_nil result
    assert_in_delta user.created_at.to_i + 1, result.created_at.to_i, 1
  end

  test "backdates a resynced user's new result to just after their previous one, not to now" do
    user = User.create!(game: "eu4", steam_id: "76500000000000405", display_name: "Resynced", score: 50,
                         synced_at: BackfillEu4Results::DIFFICULTY_SCORING_CUTOFF - 1.day,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    old_result = Result.snapshot(user)
    old_result.update_columns(created_at: BackfillEu4Results::DIFFICULTY_SCORING_CUTOFF - 1.day)

    stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
      BackfillEu4Results.call(dry_run: false)
    end

    new_result = Result.where(steam_id: user.steam_id, game: "eu4").order(:created_at).last
    assert_not_equal old_result.id, new_result.id
    assert_in_delta old_result.created_at.to_i + 1, new_result.created_at.to_i, 1
    assert_operator new_result.created_at, :<, 1.hour.ago
  end

  test "counts a private-profile failure separately, without raising" do
    User.create!(game: "eu4", steam_id: "76500000000000402", display_name: "Private", score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")

    stats = stub_module_method(Steam::UserStats, :player_achievements, ->(*) { raise Steam::SteamError }) do
      BackfillEu4Results.call(dry_run: false)
    end

    assert_equal 1, stats[:failed_private_profile]
    assert_equal 0, stats[:succeeded]
  end

  test "skips users already synced after the difficulty-scoring cutover" do
    User.create!(game: "eu4", steam_id: "76500000000000403", display_name: "AlreadyFine", score: 100,
                 synced_at: BackfillEu4Results::DIFFICULTY_SCORING_CUTOFF + 1.day,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")

    stats = BackfillEu4Results.call(dry_run: true)

    assert_equal 0, stats[:attempted]
  end

  test "does not touch other games' users" do
    User.create!(game: "vic3", steam_id: "76500000000000404", display_name: "OtherGame", score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")

    stats = BackfillEu4Results.call(dry_run: true)

    assert_equal 0, stats[:attempted]
  end
end
