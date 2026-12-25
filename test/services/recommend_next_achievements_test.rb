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
    # Two far-off ones, so a game here has more than LAST_FEW achievements left (see the last-few tests below).
    %w[ACH_FAR_1 ACH_FAR_2].each do |name|
      Achievement.create!(game: "vic3", steam_api_name: name, name: name, description: "d", global_percent: 0.1, points: 900,
        rarity_tier: "red", difficulty_points: 900, difficulty_tier: "insane", synced_at: Time.current)
    end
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
  # Unlocks enough in this tier (Achievement::PROVEN_COUNT) for it to count as the player's proven frontier.
  def unlock_frontier(tier)
    Achievement::PROVEN_COUNT.times do |i|
      achievement = Achievement.create!(game: "vic3", steam_api_name: "ACH_FRONTIER_#{tier}_#{i}", name: "Frontier #{tier} #{i}",
        description: "d", global_percent: 1, points: 1, rarity_tier: "brown", difficulty_points: 1, difficulty_tier: tier, synced_at: Time.current)
      UserAchievement.create!(user: @user, achievement: achievement, unlocked_at: Time.current)
    end
  end

  test "stores the AI-chosen locked achievements and reason, in the order returned" do
    call_with_fake_client(%({"picks": ["ACH_B", "ACH_A"], "why": "These build on your progress."}))

    @user.reload
    assert_equal [ @b.id, @a.id ], @user.recommended_achievement_ids
    assert_equal "These build on your progress.", @user.recommended_reason
  end

  test "falls back to one achievement per eligible tier, closest to the frontier first, and a generic reason on unparseable output" do
    # @c is medium-tier, out of reach for a brand new player (see
    # "excludes tiers..." below), so the fallback only has @a/@b to draw from,
    # one per tier: very_easy (@a) then easy (@b) -- both eligible tiers here.
    call_with_fake_client("not json")

    @user.reload
    assert_equal [ @a.id, @b.id ], @user.recommended_achievement_ids
    assert_match(/near your current frontier/, @user.recommended_reason)
  end

  test "falls back when the response is valid JSON but not the expected shape" do
    call_with_fake_client(%(["ACH_A", "ACH_B"]))

    @user.reload
    assert_equal [ @a.id, @b.id ], @user.recommended_achievement_ids
    assert_match(/near your current frontier/, @user.recommended_reason)
  end

  test "falls back instead of settling for fewer than 3 when a pick is hallucinated but real candidates exist" do
    # Regression test: a hallucinated (or duplicate) name silently dropping
    # out of "picks" used to be accepted as-is, so a result could show only
    # 1-2 achievements instead of 3 even though a real 3rd candidate (@b)
    # was sitting right there in the pool.
    call_with_fake_client(%({"picks": ["ACH_A", "ACH_MADE_UP"], "why": "Because."}))

    @user.reload
    assert_equal [ @a.id, @b.id ].sort, @user.recommended_achievement_ids.sort
    assert_match(/near your current frontier/, @user.recommended_reason)
  end

  test "with fewer than 3 left in the player's difficulty window, fills the pool from the tiers below, closest first" do
    # Frontier is insane, so the window is hard/very_hard/insane. Only one locked achievement is in it (the far
    # ones are unlocked here), and @a/@b/@c (very_easy/easy/medium) sit below it, like a player near the end.
    unlock_frontier("insane")
    Achievement.where(steam_api_name: %w[ACH_FAR_1 ACH_FAR_2]).find_each do |far|
      UserAchievement.create!(user: @user, achievement: far, unlocked_at: Time.current)
    end
    only_candidate = Achievement.create!(game: "vic3", steam_api_name: "ACH_ONLY", name: "Only", description: "d",
      global_percent: 3, points: 39, rarity_tier: "red", difficulty_points: 39, difficulty_tier: "hard", synced_at: Time.current)

    fake = call_with_fake_client(%({"picks": ["ACH_ONLY", "ACH_C", "ACH_B"], "why": "Because."}))

    @user.reload
    assert_equal [ only_candidate.id, @c.id, @b.id ], @user.recommended_achievement_ids
    assert_equal "Because.", @user.recommended_reason
    prompt = fake.last_messages[1][:content]
    assert_includes prompt, "ACH_C"
    assert_includes prompt, "ACH_B"
    assert_not_includes prompt, "ACH_A", "only as many tiers down as it takes to reach 3"
  end

  test "does not call the AI again when the unlocked set hasn't changed" do
    # Two picks, matching the candidate pool's own size (@a/@b -- see
    # setup) -- a single pick here is < the pool's min(size, 3) and would
    # itself be rejected as "insufficient picks", which since
    # recommendations_source_hash no longer advances on any fallback,
    # would make the second call below retry for a wrong reason.
    fake = call_with_fake_client(%({"picks": ["ACH_B", "ACH_A"], "why": "Because."}))
    assert_equal 1, fake.call_count

    generator = RecommendNextAchievements.new(@user.reload, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    generator.call

    assert_equal 1, fake.call_count
  end

  test "recomputes once a new achievement is actually unlocked" do
    fake = call_with_fake_client(%({"picks": ["ACH_B", "ACH_A"], "why": "Because."}))
    assert_equal 1, fake.call_count
    UserAchievement.create!(user: @user, achievement: @a, unlocked_at: Time.current)

    generator = RecommendNextAchievements.new(@user.reload, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    generator.call

    # Not pinned to exactly 2: with @a now unlocked the same canned reply
    # may or may not validate against the new pool (and a miss retries).
    assert_operator fake.call_count, :>, 1
  end

  test "fallback favors tiers near the player's frontier instead of collapsing to the single hardest one" do
    # Regression test for a real bug: sorting the whole (already balanced)
    # candidate pool by points and taking the top 3 always collapsed to the
    # single hardest eligible tier, since that tier's achievements always
    # score highest -- defeating the deliberate tier spread #candidate_pool
    # builds. Frontier is "hard", so eligible_tiers is medium/hard/very_hard
    # (see #eligible_tiers -- the top 3 tiers up to the ceiling, not
    # everything from very_easy); 3 very_hard-tier achievements (all
    # outscoring @a/@b/@c) would, under the old logic, be the ENTIRE result.
    unlock_frontier("hard")
    hard = Achievement.create!(game: "vic3", steam_api_name: "ACH_HARD", name: "Hard", description: "d",
      global_percent: 3, points: 500, rarity_tier: "red", difficulty_points: 500, difficulty_tier: "hard", synced_at: Time.current)
    very_hard = Achievement.create!(game: "vic3", steam_api_name: "ACH_VERY_HARD", name: "Very Hard", description: "d",
      global_percent: 1, points: 900, rarity_tier: "violet", difficulty_points: 900, difficulty_tier: "very_hard", synced_at: Time.current)

    call_with_fake_client("not json")

    @user.reload
    picked_tiers = @user.recommended_achievement_ids.map { |id| Achievement.find(id).difficulty_tier }
    assert_equal %w[medium hard very_hard], picked_tiers
    assert_includes @user.recommended_achievement_ids, hard.id
    assert_includes @user.recommended_achievement_ids, very_hard.id
  end

  test "caps each difficulty tier's contribution to the candidate pool, not just the total" do
    # Unlock a hard-tier achievement so eligible_tiers is medium/hard/
    # very_hard (see #eligible_tiers) -- 3 tiers, so each gets
    # CANDIDATE_LIMIT / 3 = 20 of the pool.
    unlock_frontier("hard")

    # 80 extra very_hard-tier achievements -- far more than one tier's
    # share (20) of the pool.
    (1..80).each do |i|
      Achievement.create!(game: "vic3", steam_api_name: "ACH_EXTRA_#{i}", name: "Extra #{i}", description: "d",
        global_percent: 50, points: i, rarity_tier: "brown", difficulty_points: i, difficulty_tier: "very_hard", synced_at: Time.current)
    end

    fake = call_with_fake_client(%({"picks": ["ACH_C"], "why": "Because."}))

    prompt = fake.last_messages[1][:content]
    locked_section = prompt.split("Locked achievements to choose from:").last
    listed = locked_section.scan(/id: (\S+) \| .+? \| .+? \| difficulty: (\S+)/)
    very_hard_ids = listed.select { |_id, tier| tier == "very_hard" }.map(&:first)

    assert_equal 20, very_hard_ids.size
    assert_includes very_hard_ids, "ACH_EXTRA_80" # hardest (highest points) of the very_hard extras
    assert_not_includes very_hard_ids, "ACH_EXTRA_1" # easiest, correctly excluded
  end

  test "spreads the candidate pool across all eligible difficulty tiers instead of only the hardest one" do
    # Without balancing, a low-progress player's candidate pool comes back
    # 100% of whatever's the hardest eligible tier, since difficulty ==
    # points ranking -- leaving the model unable to ever suggest anything
    # "within reach". Frontier is "hard", so eligible_tiers is medium/hard/
    # very_hard (see #eligible_tiers) -- this also confirms very_easy/easy/
    # insane achievements, though they exist, never reach the prompt at all.
    unlock_frontier("hard")

    %w[very_easy easy medium hard very_hard insane].each do |tier|
      20.times do |i|
        Achievement.create!(game: "vic3", steam_api_name: "ACH_#{tier}_#{i}", name: "#{tier} #{i}", description: "d",
          global_percent: 50, points: 50, rarity_tier: "brown", difficulty_points: 50, difficulty_tier: tier, synced_at: Time.current)
      end
    end

    fake = call_with_fake_client(%({"picks": ["ACH_C"], "why": "Because."}))

    prompt = fake.last_messages[1][:content]
    locked_section = prompt.split("Locked achievements to choose from:").last
    tiers_present = locked_section.scan(/difficulty: (\S+)/).flatten.uniq.sort

    assert_equal %w[hard medium very_hard], tiers_present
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

    prompt = fake.last_messages[1][:content]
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

    prompt = fake.last_messages[1][:content]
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

    prompt = fake.last_messages[1][:content]
    assert_not_includes prompt, "ACH_HOI4"
  end

  test "returns no recommendations or reason once every achievement is unlocked" do
    Achievement.where(game: "vic3").find_each { |achievement| UserAchievement.create!(user: @user, achievement: achievement, unlocked_at: Time.current) }

    fake = FakeClient.new("{}")
    generator = RecommendNextAchievements.new(@user, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { fake }
    generator.call

    @user.reload
    assert_equal [], @user.recommended_achievement_ids
    assert_nil @user.recommended_reason
    assert_equal 0, fake.call_count
  end

  test "with only 1 to 3 achievements left, recommends exactly those, whatever their difficulty, with no AI call" do
    unlocked = Achievement.where(game: "vic3").where.not(id: [ @a.id, @c.id ])
    unlocked.find_each { |achievement| UserAchievement.create!(user: @user, achievement: achievement, unlocked_at: Time.current) }

    fake = call_with_fake_client("{}")

    @user.reload
    assert_equal [ @c.id, @a.id ], @user.recommended_achievement_ids
    assert_equal "Well, you've unlocked everything else, so there is nothing else for you to unlock apart from these 2. Good luck!",
                 @user.recommended_reason
    assert_equal 0, fake.call_count
  end

  test "the last-few sentence for a single achievement left" do
    assert_equal "Well, you've unlocked everything else, so there is nothing else for you to unlock apart from this one. Good luck!",
                 RecommendNextAchievements.last_few_reason(1)
  end

  class RaisingClient
    attr_reader :call_count

    def initialize
      @call_count = 0
    end

    def chat = self
    def completions = self

    def create(**)
      @call_count += 1
      raise "boom"
    end
  end

  test "leaves recommendations_source_hash stale after a real failure, so the next call retries instead of being stuck on the fallback forever" do
    # Regression test: recommendations_source_hash used to advance on a
    # fallback too, so one transient OpenAI failure (rate limit, a
    # network blip, an unparseable response) permanently locked a player
    # out of ever getting a personalized recommendation again until
    # their unlocked achievements next changed -- confirmed live twice.
    raising = RaisingClient.new
    generator = RecommendNextAchievements.new(@user, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { raising }
    generator.call

    @user.reload
    assert_nil @user.recommendations_source_hash
    assert_match(/near your current frontier/, @user.recommended_reason)

    # Same unlocked set as before -- a successful call should normally be
    # skipped (see "does not call the AI again..."), but the prior attempt
    # failed, so this should retry for real instead. Two picks, matching
    # the candidate pool's own size (@a/@b -- see setup), so this is
    # unambiguously a real AI success rather than an "insufficient picks"
    # fallback of its own.
    succeeding = FakeClient.new(%({"picks": ["ACH_B", "ACH_A"], "why": "Because."}))
    retry_generator = RecommendNextAchievements.new(@user.reload, client_ip: "1.2.3.4")
    retry_generator.define_singleton_method(:client) { succeeding }
    retry_generator.call

    @user.reload
    assert_equal 1, succeeding.call_count
    assert_equal [ @b.id, @a.id ], @user.recommended_achievement_ids
    assert_equal "Because.", @user.recommended_reason
    assert_not_nil @user.recommendations_source_hash
  end

  test "asks the AI again when the stored recommendation is the fallback, even with an up-to-date hash" do
    # Players who got the fallback in September 2026, when it still advanced the hash, kept getting it back.
    generator = RecommendNextAchievements.new(@user, client_ip: "1.2.3.4")
    @user.update!(recommendations_source_hash: generator.send(:source_hash),
                  recommended_reason: RecommendNextAchievements::FALLBACK_WHY, recommended_achievement_ids: [ @a.id ])
    succeeding = FakeClient.new(%({"picks": ["ACH_B", "ACH_A"], "why": "Because."}))
    generator = RecommendNextAchievements.new(@user.reload, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { succeeding }
    generator.call

    assert_equal 1, succeeding.call_count
    assert_equal "Because.", @user.reload.recommended_reason
  end

  # Hands back each queued response in turn (repeating the last one).
  class SequenceClient
    attr_reader :call_count, :messages_per_call

    def initialize(*contents)
      @contents = contents
      @call_count = 0
      @messages_per_call = []
    end

    def chat = self
    def completions = self

    def create(messages:, **)
      @messages_per_call << messages
      content = @contents[[ @call_count, @contents.size - 1 ].min]
      @call_count += 1
      OpenStruct.new(choices: [ OpenStruct.new(message: OpenStruct.new(content: content)) ])
    end
  end

  def call_with_client(client)
    generator = RecommendNextAchievements.new(@user, client_ip: "1.2.3.4")
    generator.define_singleton_method(:client) { client }
    generator.call
  end

  def capture_rails_log
    io = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)
    yield
    io.string
  ensure
    Rails.logger = original
  end

  test "retries once when the first response is unusable, and uses a valid second one" do
    client = SequenceClient.new(%({"picks": ["ACH_A", "ACH_MADE_UP"], "why": "Nope."}), %({"picks": ["ACH_B", "ACH_A"], "why": "Second time."}))

    call_with_client(client)

    @user.reload
    assert_equal 2, client.call_count
    assert_equal [ @b.id, @a.id ], @user.recommended_achievement_ids
    assert_equal "Second time.", @user.recommended_reason
    assert_not_nil @user.recommendations_source_hash
    # Each attempt is a real OpenAI call, so each consumes a rate-limit slot.
    assert_equal 2, IpRecommendationCount.find_by!(ip_address: "1.2.3.4", date: Date.current).count
  end

  test "on a retry, shows the AI its last answer and names the ids that are not in the list" do
    bad = %({"picks": ["ACH_A", "ACH_MADE_UP"], "why": "Nope."})
    client = SequenceClient.new(bad, %({"picks": ["ACH_B", "ACH_A"], "why": "Fixed."}))

    call_with_client(client)

    first, second = client.messages_per_call
    assert_equal 2, first.size
    assert_equal({ role: "assistant", content: bad }, second[2])
    assert_equal "user", second[3][:role].to_s
    assert_match(/ACH_MADE_UP/, second[3][:content])
    assert_match(/not in the locked list/, second[3][:content])
    assert_equal "Fixed.", @user.reload.recommended_reason
  end

  test "allows a third try when the first two are unusable" do
    client = SequenceClient.new(%({"picks": ["ACH_MADE_UP"], "why": "Bad."}), "not json", %({"picks": ["ACH_B", "ACH_A"], "why": "Third time."}))

    call_with_client(client)

    assert_equal 3, client.call_count
    assert_equal "Third time.", @user.reload.recommended_reason
  end

  test "retries once on invalid JSON too" do
    client = SequenceClient.new("not json", %({"picks": ["ACH_B", "ACH_A"], "why": "Recovered."}))

    call_with_client(client)

    assert_equal 2, client.call_count
    assert_equal "Recovered.", @user.reload.recommended_reason
  end

  test "gives up after two retries, falls back, and leaves the source hash stale so the next call retries" do
    client = SequenceClient.new(%({"picks": ["ACH_MADE_UP"], "why": "Bad."}))

    call_with_client(client)

    @user.reload
    assert_equal 3, client.call_count
    assert_match(/near your current frontier/, @user.recommended_reason)
    assert_nil @user.recommendations_source_hash
  end

  test "logs the raw response and why it was unusable, for every failed attempt" do
    client = SequenceClient.new(%({"picks": ["ACH_A", "ACH_MADE_UP"], "why": "Bad."}), "not json at all")

    output = capture_rails_log { call_with_client(client) }

    assert_match(%r{attempt 1/3.*only 1 of 2 picks matched real achievement ids.*ACH_MADE_UP}, output)
    assert_match(%r{attempt 2/3.*not valid JSON.*not json at all}, output)
  end

  test "reports to Sentry once, after the retries also fail, with the raw response" do
    reported = []
    client = SequenceClient.new(%({"picks": []}))

    stub_module_method(Sentry, :initialized?, true) do
      stub_module_method(Sentry, :capture_message, ->(message, **options) { reported << [ message, options ] }) do
        call_with_client(client)
      end
    end

    assert_equal 1, reported.size
    message, options = reported.first
    assert_match(/gave up after 3 unusable/, message)
    assert_equal @user.id, options[:extra][:user_id]
    assert_match(/picks/, options[:extra][:raw_response])
  end

  test "does not retry after an exception" do
    raising = RaisingClient.new

    call_with_client(raising)

    assert_equal 1, raising.call_count
  end

  test "advances recommendations_source_hash normally after a successful AI pick" do
    call_with_fake_client(%({"picks": ["ACH_B", "ACH_A"], "why": "Because."}))

    @user.reload
    assert_not_nil @user.recommendations_source_hash
  end
end
