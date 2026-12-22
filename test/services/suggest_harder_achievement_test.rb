require "test_helper"
require "ostruct"

class SuggestHarderAchievementTest < ActiveSupport::TestCase
  class FakeClient
    attr_reader :call_count, :last_messages

    def initialize(content)
      @content = content
      @call_count = 0
    end

    def chat = self
    def completions = self

    def create(messages:, **)
      @call_count += 1
      @last_messages = messages
      OpenStruct.new(choices: [ OpenStruct.new(message: OpenStruct.new(content: @content)) ])
    end
  end

  setup do
    @user = User.create!(game: "vic3", steam_id: "76500000000000030", display_name: "Tester")
  end

  def call_with_fake_client(content)
    fake = FakeClient.new(content)
    generator = SuggestHarderAchievement.new(@user, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    result = generator.call
    [ result, fake ]
  end

  # Unlocks enough in this tier (Achievement::PROVEN_COUNT) for it to count as the player's proven frontier.
  def unlock(tier)
    Achievement::PROVEN_COUNT.times do |i|
      achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_UNLOCKED_#{tier}_#{i}", name: "Unlocked #{tier} #{i}",
        description: "d", global_percent: 1, points: 1, rarity_tier: "brown", difficulty_points: 1, difficulty_tier: tier, synced_at: Time.current)
      UserAchievement.create!(user: @user, achievement: achievement, unlocked_at: Time.current)
    end
  end

  def create_achievement(tier, name:)
    Achievement.create!(game: "vic3", steam_api_name: name, name: name, description: "d", global_percent: 5, points: 50,
      rarity_tier: "red", difficulty_points: 50, difficulty_tier: tier, synced_at: Time.current)
  end

  test "suggests from the tier directly above the player's own frontier" do
    # Frontier is medium (furthest unlocked) -- "something harder" should
    # draw from hard (one tier up from their own proven frontier), not
    # very_hard. Not "one beyond RecommendNextAchievements' ceiling"
    # (which is itself frontier + 1) -- that double-counts and skips a
    # tier the player has never touched.
    unlock("medium")
    hard_achievement = create_achievement("hard", name: "ACH_HARD")
    very_hard_achievement = create_achievement("very_hard", name: "ACH_VERY_HARD")

    result, = call_with_fake_client(%({"picks": ["ACH_HARD"], "why": "A real step up."}))

    assert_equal [ hard_achievement.id ], result[:ids]
    assert_equal "A real step up.", result[:why]
    assert_equal [ hard_achievement.id ], @user.reload.harder_achievement_ids
    assert_equal "A real step up.", @user.harder_reason
    assert_not_equal very_hard_achievement.id, result[:ids].first
  end

  test "falls back to achievements from that tier (not a distractor tier) on unparseable output" do
    # No unlocks yet -- frontier floors at 0 (very_easy), so harder_tier
    # is "easy", one tier up. The "medium" one is a distractor from a
    # tier this call shouldn't touch at all. difficulty_points is a flat
    # per-tier constant in reality, so the fallback picks randomly within
    # the tier rather than by "highest points" -- only the tier membership
    # (and excluding the distractor) is a guaranteed invariant here.
    easy_low = Achievement.create!(game: "vic3", steam_api_name: "ACH_EASY_LOW", name: "Easy Low", description: "d",
      global_percent: 10, points: 30, rarity_tier: "green", difficulty_points: 30, difficulty_tier: "easy", synced_at: Time.current)
    easy_high = Achievement.create!(game: "vic3", steam_api_name: "ACH_EASY_HIGH", name: "Easy High", description: "d",
      global_percent: 8, points: 60, rarity_tier: "green", difficulty_points: 60, difficulty_tier: "easy", synced_at: Time.current)
    create_achievement("medium", name: "ACH_MEDIUM")

    result, = call_with_fake_client("not json")

    assert_equal [ easy_low.id, easy_high.id ].sort, result[:ids].sort
    assert_match(/next tier up/, result[:why])
  end

  test "reports there's nothing harder once every achievement in the top tier is unlocked, if easier ones are still locked" do
    unlock("insane")
    # An easier achievement the player HASN'T unlocked -- keeps this test
    # distinct from true 100% completion (see the test below), which gets
    # different, celebratory copy rather than this flat "tier exhausted" one.
    create_achievement("easy", name: "ACH_EASY_STILL_LOCKED")

    result, fake = call_with_fake_client(%({"picks": ["whatever"], "why": "n/a"}))

    assert_equal [], result[:ids]
    assert_match(/hardest tier/, result[:why])
    assert_equal 0, fake.call_count
    assert_equal [], @user.reload.harder_achievement_ids
  end

  test "congratulates the player instead once they've unlocked literally every achievement in this game" do
    unlock("insane") # the only vic3 achievement that exists in this test's DB
    # A DIFFERENT game's achievement must not count toward "every achievement" here.
    Achievement.create!(game: "hoi4", steam_api_name: "ACH_OTHER_GAME", name: "Other Game", description: "d",
      global_percent: 5, points: 50, rarity_tier: "red", difficulty_points: 50, difficulty_tier: "insane", synced_at: Time.current)

    result, fake = call_with_fake_client(%({"picks": ["whatever"], "why": "n/a"}))

    assert_equal [], result[:ids]
    assert_match(/unlocked every achievement/, result[:why])
    assert_no_match(/hardest tier/, result[:why])
    assert_equal 0, fake.call_count
  end

  test "still suggests from the top tier when the player has only unlocked SOME of it, not all" do
    # Regression test: unlocking even a single insane-tier achievement
    # made harder_tier go out of range (frontier + 1 has nowhere to point
    # once frontier is already the last tier), reporting "nothing harder
    # left" even with other insane achievements still locked.
    unlock("insane")
    still_locked = create_achievement("insane", name: "ACH_INSANE_STILL_LOCKED")

    result, = call_with_fake_client(%({"picks": ["ACH_INSANE_STILL_LOCKED"], "why": "The last one standing."}))

    assert_equal [ still_locked.id ], result[:ids]
    assert_equal "The last one standing.", result[:why]
  end

  test "fallback varies across repeated calls instead of always surfacing the same achievements" do
    # Regression test for a real bug reported on eu4.jane.berlin:
    # difficulty_points is a flat per-tier constant (see
    # Achievement::DIFFICULTY_POINTS), so every achievement in a tier ties
    # on it -- a deterministic "highest difficulty_points" sort/pick always
    # surfaced the exact same handful of achievements, for every player.
    # 10 same-tier, same-difficulty_points achievements here, matching real
    # data shape.
    unlock("medium")
    10.times { |i| create_achievement("hard", name: "ACH_H_#{i}") }

    seen = 15.times.flat_map { call_with_fake_client("not json").first[:ids] }.uniq

    assert_operator seen.size, :>, 3, "expected variety across repeated fallback calls, got only #{seen.size} distinct picks"
  end

  test "accepts a partial AI match when the candidate pool itself only has that many" do
    unlock("medium")
    hard_achievement = create_achievement("hard", name: "ACH_HARD")

    result, = call_with_fake_client(%({"picks": ["ACH_HARD", "ACH_MADE_UP"], "why": "Because."}))

    assert_equal [ hard_achievement.id ], result[:ids]
  end

  test "falls back instead of settling for fewer than 3 when a pick is hallucinated but real candidates exist" do
    unlock("medium")
    hard_a = create_achievement("hard", name: "ACH_HARD_A")
    hard_b = create_achievement("hard", name: "ACH_HARD_B")
    create_achievement("hard", name: "ACH_HARD_C")

    result, = call_with_fake_client(%({"picks": ["ACH_HARD_A", "ACH_HARD_B", "ACH_MADE_UP"], "why": "Because."}))

    assert_equal 3, result[:ids].size
    assert_includes result[:ids], hard_a.id
    assert_includes result[:ids], hard_b.id
    assert_match(/next tier up/, result[:why])
  end

  test "runs again on repeated calls, unlike RecommendNextAchievements' source-hash caching" do
    unlock("medium")
    create_achievement("hard", name: "ACH_HARD_1")

    _result, fake = call_with_fake_client(%({"picks": ["ACH_HARD_1"], "why": "Because."}))
    assert_equal 1, fake.call_count

    generator = SuggestHarderAchievement.new(@user.reload, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    generator.call

    assert_equal 2, fake.call_count
  end

  test "never suggests another game's achievements" do
    unlock("medium")
    Achievement.create!(game: "hoi4", steam_api_name: "ACH_HOI4_HARD", name: "HOI4 Hard", description: "d",
      global_percent: 5, points: 50, rarity_tier: "red", difficulty_points: 50, difficulty_tier: "hard", synced_at: Time.current)
    hard_achievement = create_achievement("hard", name: "ACH_HARD")

    result, = call_with_fake_client(%({"picks": ["ACH_HARD"], "why": "Because."}))

    assert_equal [ hard_achievement.id ], result[:ids]
  end
end
