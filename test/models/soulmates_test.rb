require "test_helper"

class SoulmatesTest < ActiveSupport::TestCase
  setup do
    # 10 achievements, a0 the most common and a9 the rarest.
    @names = (0..9).map { |i| "a#{i}" }
    @names.each_with_index do |name, i|
      Achievement.create!(game: "eu4", steam_api_name: name, name: "Ach #{i}", global_percent: 50.0 / (i + 1),
                          points: 10, rarity_tier: "brown", synced_at: Time.current)
    end
    @steam_id = 76_500_000_000_001_000
  end

  # Unlocks in the order given, one day apart (stored newest first, like Result.snapshot does).
  def player(name, unlocks, game: "eu4", steam_id: (@steam_id += 1).to_s, created_at: Time.current)
    snapshot = unlocks.each_with_index.map do |unlock, day|
      { "name" => unlock, "steam_api_name" => unlock, "difficulty_tier" => "easy", "unlocked_at" => (Time.utc(2026) + day.days).iso8601 }
    end.reverse
    Result.create!(game: game, steam_id: steam_id, display_name: name, score: 1, tier_key: "brown", tier_name: "Novice",
                   unlocked_count: unlocks.size, total_achievements_count: 10, unlocked_snapshot: snapshot, created_at: created_at)
  end

  test "the closest players first, sharing rare achievements counting more than common ones" do
    me = player("Me", %w[a0 a1 a2 a3 a8 a9])
    rare_twin = player("Rare twin", %w[a0 a1 a3 a8 a9])
    common_twin = player("Common twin", %w[a0 a1 a2 a3 a4])
    stranger = player("Stranger", %w[a4 a5 a6 a7 a0])

    matches = Soulmates.for(me)

    assert_equal [ rare_twin, common_twin, stranger ], matches.map(&:result)
    assert_equal 5, matches.first.shared_count
    assert_equal %w[a9 a8 a3], matches.first.rare_shared.map(&:steam_api_name)
    assert_operator matches.first.percent, :>, matches.second.percent
    assert_not matches.first.journey
  end

  test "only each player's latest result, never the player themself, and not players with too few unlocks" do
    me = player("Me", %w[a0 a1 a2 a3 a4])
    player("Me again", %w[a0 a1 a2 a3 a4], steam_id: me.steam_id, created_at: 1.day.ago)
    old = player("Friend", %w[a0 a1 a2 a3 a4], steam_id: "76500000000009999", created_at: 1.day.ago)
    latest = player("Friend", %w[a0 a1 a2 a3 a5], steam_id: "76500000000009999")
    player("Newcomer", %w[a0 a1])
    player("Other game", %w[a0 a1 a2 a3 a4], game: "hoi4")

    assert_equal [ latest ], Soulmates.for(me).map(&:result)
    assert_not_includes Soulmates.for(me).map(&:result), old
  end

  test "players with all achievements are matched with each other by the order they unlocked them" do
    me = player("Me", @names)
    same_order = player("Same order", @names)
    reversed = player("Reversed", @names.reverse)
    player("Almost", @names.first(6))

    matches = Soulmates.for(me)

    assert_equal [ same_order, reversed ], matches.map(&:result)
    assert matches.all?(&:journey)
    assert_equal 100, matches.first.percent
    assert_equal 10, matches.first.longest_chain
    assert_equal(-100, matches.second.percent)
  end

  test "Jane only shows up on EU4 and Victoria 3" do
    Achievement.where(game: "eu4").find_each { |a| Achievement.create!(a.attributes.except("id").merge("game" => "hoi4")) }
    hoi4_me = player("Me", %w[a0 a1 a2 a3 a4], game: "hoi4")
    player("Jane", %w[a0 a1 a2 a3 a4], game: "hoi4", steam_id: Game::NEVER_FEATURED.first)
    eu4_me = player("Me", %w[a0 a1 a2 a3 a4])
    eu4_jane = player("Jane", %w[a0 a1 a2 a3 a4], steam_id: Game::NEVER_FEATURED.first)

    assert_empty Soulmates.for(hoi4_me)
    assert_equal [ eu4_jane ], Soulmates.for(eu4_me).map(&:result)
  end

  test "rare but easy achievements only fill up the rarest shared when there aren't enough others" do
    Achievement.find_by(steam_api_name: "a9").update!(difficulty_tier: "very_easy")
    Achievement.find_by(steam_api_name: "a8").update!(difficulty_tier: "hard")
    me = player("Me", %w[a0 a1 a2 a3 a8 a9])
    player("Twin", %w[a0 a1 a2 a3 a8 a9])

    assert_equal %w[a8 a3 a2], Soulmates.for(me).first.rare_shared.map(&:steam_api_name)

    Achievement.where(steam_api_name: %w[a0 a1 a2 a3]).update_all(difficulty_tier: "easy")
    assert_equal %w[a8 a9 a3], Soulmates.for(me).first.rare_shared.map(&:steam_api_name)
  end
end
