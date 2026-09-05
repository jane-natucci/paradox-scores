require "test_helper"
require "ostruct"

class RecommendNextAchievementsTest < ActiveSupport::TestCase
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
    @user = User.create!(game: "vic3", steam_id: "76500000000000002", display_name: "Tester")
    @a = Achievement.create!(game: "vic3", steam_api_name: "ACH_A", name: "A", description: "d", global_percent: 50, points: 100, rarity_tier: "brown",
      difficulty_points: 100, difficulty_tier: "very_easy", synced_at: Time.current)
    @b = Achievement.create!(game: "vic3", steam_api_name: "ACH_B", name: "B", description: "d", global_percent: 30, points: 200, rarity_tier: "yellow",
      difficulty_points: 200, difficulty_tier: "easy", synced_at: Time.current)
    @c = Achievement.create!(game: "vic3", steam_api_name: "ACH_C", name: "C", description: "d", global_percent: 10, points: 300, rarity_tier: "green",
      difficulty_points: 300, difficulty_tier: "medium", synced_at: Time.current)
  end

  def call_with_fake_client(content)
    fake = FakeClient.new(content)
    generator = RecommendNextAchievements.new(@user, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    generator.call
    fake
  end

  # Gives @user a single unlocked achievement of the given difficulty tier,
  # so tier-eligibility gating treats that tier as this player's frontier.
  def unlock_frontier(tier)
    achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_FRONTIER_#{tier}", name: "Frontier #{tier}",
      description: "d", global_percent: 1, points: 1, rarity_tier: "brown", difficulty_points: 1, difficulty_tier: tier, synced_at: Time.current)
    UserAchievement.create!(user: @user, achievement: achievement, unlocked_at: Time.current)
  end

  test "stores the AI-chosen locked achievements and reason, in the order returned" do
    call_with_fake_client(%({"picks": ["ACH_B", "ACH_A"], "why": "These build on your progress."}))

    @user.reload
    assert_equal [ @b.id, @a.id ], @user.recommended_achievement_ids
    assert_equal "These build on your progress.", @user.recommended_reason
  end

  test "falls back to the highest-difficulty locked achievements and a generic reason on unparseable output" do
    # @c is medium-tier, out of reach for a brand new player (see
    # "excludes tiers..." below), so the fallback only has @a/@b to draw from.
    call_with_fake_client("not json")

    @user.reload
    assert_equal [ @b.id, @a.id ], @user.recommended_achievement_ids
    assert_match(/hardest achievements within your reach/, @user.recommended_reason)
  end

  test "falls back when the response is valid JSON but not the expected shape" do
    call_with_fake_client(%(["ACH_A", "ACH_B"]))

    @user.reload
    assert_equal [ @b.id, @a.id ], @user.recommended_achievement_ids
    assert_match(/hardest achievements within your reach/, @user.recommended_reason)
  end

  test "ignores hallucinated names not in the locked list" do
    call_with_fake_client(%({"picks": ["ACH_A", "ACH_MADE_UP"], "why": "Because."}))

    @user.reload
    assert_equal [ @a.id ], @user.recommended_achievement_ids
    assert_equal "Because.", @user.recommended_reason
  end

  test "does not call the AI again when the unlocked set hasn't changed" do
    fake = call_with_fake_client(%({"picks": ["ACH_A"], "why": "Because."}))
    assert_equal 1, fake.call_count

    generator = RecommendNextAchievements.new(@user.reload, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    generator.call

    assert_equal 1, fake.call_count
  end

  test "recomputes once a new achievement is actually unlocked" do
    fake = call_with_fake_client(%({"picks": ["ACH_A"], "why": "Because."}))
    UserAchievement.create!(user: @user, achievement: @a, unlocked_at: Time.current)

    generator = RecommendNextAchievements.new(@user.reload, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    generator.call

    assert_equal 2, fake.call_count
  end

  test "caps each difficulty tier's contribution to the candidate pool, not just the total" do
    # Unlock an insane-tier achievement first so this player's frontier
    # makes all 6 tiers eligible -- otherwise tier gating (see "excludes
    # tiers..." below) would exclude most of them regardless of count.
    unlock_frontier("insane")

    # 80 extra very_easy-tier achievements -- far more than one tier's
    # share (CANDIDATE_LIMIT / 6 tiers = 10) of the pool.
    (1..80).each do |i|
      Achievement.create!(game: "vic3", steam_api_name: "ACH_EXTRA_#{i}", name: "Extra #{i}", description: "d",
        global_percent: 50, points: i, rarity_tier: "brown", difficulty_points: i, difficulty_tier: "very_easy", synced_at: Time.current)
    end

    fake = call_with_fake_client(%({"picks": ["ACH_C"], "why": "Because."}))

    prompt = fake.last_messages.last[:content]
    locked_section = prompt.split("Locked achievements to choose from:").last
    listed = locked_section.scan(/id: (\S+) \| .+? \| .+? \| difficulty: (\S+)/)
    very_easy_ids = listed.select { |_id, tier| tier == "very_easy" }.map(&:first)

    assert_equal 10, very_easy_ids.size
    assert_includes very_easy_ids, "ACH_EXTRA_80" # hardest (highest points) of the very_easy extras
    assert_not_includes very_easy_ids, "ACH_EXTRA_1" # easiest, correctly excluded
  end

  test "spreads the candidate pool across all difficulty tiers instead of only the hardest one" do
    # Without balancing, a low-progress player's candidate pool comes back
    # 100% insane (the hardest tier), since difficulty == points ranking --
    # leaving the model unable to ever suggest anything "within reach".
    # Unlocking an insane achievement first makes all 6 tiers eligible, so
    # this test isolates the balancing behavior from the tier gating below.
    unlock_frontier("insane")

    %w[very_easy easy medium hard very_hard insane].each do |tier|
      20.times do |i|
        Achievement.create!(game: "vic3", steam_api_name: "ACH_#{tier}_#{i}", name: "#{tier} #{i}", description: "d",
          global_percent: 50, points: 50, rarity_tier: "brown", difficulty_points: 50, difficulty_tier: tier, synced_at: Time.current)
      end
    end

    fake = call_with_fake_client(%({"picks": ["ACH_C"], "why": "Because."}))

    prompt = fake.last_messages.last[:content]
    locked_section = prompt.split("Locked achievements to choose from:").last
    tiers_present = locked_section.scan(/difficulty: (\S+)/).flatten.uniq.sort

    assert_equal %w[easy hard insane medium very_easy very_hard], tiers_present
  end

  test "excludes tiers the player hasn't proven they can reach" do
    # Regression test: a real beginner (19 achievements, all easy/medium
    # difficulty) was recommended 3 simultaneous top-tier achievements --
    # rebalancing the pool's tier *distribution* wasn't enough, since the
    # model still freely picked from whatever tiers were present. This
    # player's frontier is medium, so hard should still be offered as a
    # next step, but insane should not appear at all.
    unlock_frontier("medium")
    insane = Achievement.create!(game: "vic3", steam_api_name: "ACH_INSANE", name: "Insane", description: "d",
      global_percent: 1, points: 900, rarity_tier: "violet", difficulty_points: 155, difficulty_tier: "insane", synced_at: Time.current)
    hard = Achievement.create!(game: "vic3", steam_api_name: "ACH_HARD", name: "Hard", description: "d",
      global_percent: 3, points: 500, rarity_tier: "red", difficulty_points: 39, difficulty_tier: "hard", synced_at: Time.current)

    fake = call_with_fake_client(%({"picks": ["ACH_A"], "why": "Because."}))

    prompt = fake.last_messages.last[:content]
    locked_section = prompt.split("Locked achievements to choose from:").last
    tiers_present = locked_section.scan(/difficulty: (\S+)/).flatten.uniq

    assert_includes tiers_present, "hard"
    assert_not_includes tiers_present, "insane"
    assert_includes locked_section, hard.steam_api_name
    assert_not_includes locked_section, insane.steam_api_name
  end

  test "doesn't blow up when the player has unlocked an achievement with no difficulty data yet" do
    # Regression test: a real CK3 player unlocked an achievement whose wiki
    # name doesn't match Steam's displayName closely enough (beyond what
    # AssignAchievementDifficulty's normalizing catches), leaving its
    # difficulty_tier nil -- eligible_tiers used to blow up computing the
    # player's frontier ("comparison of Integer with nil failed") the
    # moment any unlocked achievement had a nil tier, breaking login.
    no_difficulty_data = Achievement.create!(game: "vic3", steam_api_name: "ACH_NO_DIFFICULTY", name: "No Difficulty",
      description: "d", global_percent: 20, points: 50, rarity_tier: "yellow", difficulty_points: nil, difficulty_tier: nil, synced_at: Time.current)
    UserAchievement.create!(user: @user, achievement: no_difficulty_data, unlocked_at: Time.current)
    unlock_frontier("medium")

    assert_nothing_raised { call_with_fake_client(%({"picks": ["ACH_A"], "why": "Because."})) }
  end

  test "caps the already-unlocked list sent to the model to the hardest N, not all of them" do
    many_unlocked = (1..70).map do |i|
      achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_UNLOCKED_#{i}", name: "Unlocked #{i}", description: "d",
        global_percent: 50, points: i, rarity_tier: "brown", difficulty_points: i, difficulty_tier: "very_easy", synced_at: Time.current)
      UserAchievement.create!(user: @user, achievement: achievement, unlocked_at: Time.current)
      achievement
    end

    fake = call_with_fake_client(%({"picks": ["ACH_C"], "why": "Because."}))

    prompt = fake.last_messages.last[:content]
    unlocked_section = prompt.split("Locked achievements to choose from:").first
    listed_names = unlocked_section.lines.map(&:strip).select { |line| line.start_with?("Unlocked ") }

    assert_equal 60, listed_names.size
    assert_includes listed_names, "Unlocked 70" # hardest (highest points), included
    assert_not_includes listed_names, "Unlocked 1" # easiest, correctly excluded
  end

  test "never recommends another game's achievements" do
    # A regression test: candidate_pool used to query Achievement without
    # a game scope, so once a second game's rows shared the table, a
    # player could get recommended achievements from a game they've never
    # touched.
    Achievement.create!(game: "hoi4", steam_api_name: "ACH_HOI4", name: "HOI4 Insane Thing", description: "d",
      global_percent: 1, points: 900, rarity_tier: "violet", difficulty_points: 155, difficulty_tier: "insane", synced_at: Time.current)

    fake = call_with_fake_client(%({"picks": ["ACH_B", "ACH_A"], "why": "Because."}))

    prompt = fake.last_messages.last[:content]
    assert_not_includes prompt, "ACH_HOI4"
  end

  test "returns no recommendations or reason once every achievement is unlocked" do
    [ @a, @b, @c ].each { |achievement| UserAchievement.create!(user: @user, achievement: achievement, unlocked_at: Time.current) }

    fake = FakeClient.new("{}")
    generator = RecommendNextAchievements.new(@user, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    generator.call

    @user.reload
    assert_equal [], @user.recommended_achievement_ids
    assert_nil @user.recommended_reason
    assert_equal 0, fake.call_count
  end
end
