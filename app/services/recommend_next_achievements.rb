# Picks 3 locked achievements for a user to chase next, based on what
# they've already unlocked. Cached on the user row and only recomputed
# when their unlocked-achievement set actually changes (see #call).
class RecommendNextAchievements
  # Bump this whenever the recommendation logic itself changes meaningfully
  # (eligible-tier gating, fallback behavior, etc). It's folded into
  # #source_hash below, so an existing player whose unlocked set hasn't
  # changed still gets recomputed once under the new logic instead of
  # forever reusing a stale pre-fix recommendation. Matches eu4's own
  # version -- the tier-trimming fix that earned eu4's bump to 2 was
  # already baked into this file from the start, not a later patch, but
  # bumping to match keeps the two in sync going forward.
  ALGORITHM_VERSION = 2

  # gpt-5-mini was switched off by OpenAI in December 2026. Its successor takes reasoning_effort "low" or "none", not "minimal".
  MODEL = "gpt-5.4-mini"
  # A game's full achievement list can run several hundred entries;
  # sending every locked one (with description) would run several
  # thousand prompt tokens per call regardless of how complete the
  # player's own profile was. Capping the candidate pool (see
  # #candidate_pool, which spreads this across difficulty tiers rather
  # than just taking the hardest N) keeps this bounded.
  CANDIDATE_LIMIT = 60
  # See #fetch_recommendation. In December 2026 about 3 in 100 EU4 players got the fallback because the model invented an
  # id twice in a row, so it now gets two retries, each told what was wrong with its last answer.
  MAX_ATTEMPTS = 3
  # How much of a bad model response to keep in the log / Sentry extra.
  RAW_LOG_LIMIT = 1000
  # A player with only this many achievements left gets exactly those, whatever their difficulty, with a fixed
  # sentence and no AI call (Jane's wording, December 2026).
  LAST_FEW = 1..3
  # What a player sees when the AI couldn't help (see #fallback_recommendation).
  FALLBACK_WHY = "These span a few difficulty levels near your current frontier, not just the single hardest tier."

  def self.call(user, client_ip:)
    new(user, client_ip: client_ip).call
  end

  def initialize(user, client_ip:)
    @user = user
    @client_ip = client_ip
  end

  def call
    return if source_hash == user.recommendations_source_hash && !self.class.fallback?(user.recommended_reason)
    return recommend_last_few if LAST_FEW.cover?(all_locked.size)

    locked = candidate_pool
    fetched = locked.any? ? fetch_recommendation(locked) : nil
    result = fetched || (locked.any? ? fallback_recommendation(locked) : { ids: [], why: nil })

    # recommendations_source_hash only advances when fetch_recommendation
    # actually succeeded (or there was nothing to recommend at all) --
    # deliberately left stale after a fallback due to a real failure
    # (rate limit or an unexpected error), so the next sync/recalculate
    # retries the real AI call instead of reusing this generic pick
    # forever. Confirmed live: without this, one transient OpenAI
    # failure permanently locked a player out of a personalized
    # recommendation until their unlocked achievements next changed --
    # which for some players could be a very long time.
    new_hash = (fetched || locked.empty?) ? source_hash : user.recommendations_source_hash

    user.update!(
      recommended_achievement_ids: result[:ids],
      recommended_reason: result[:why],
      recommendations_source_hash: new_hash,
      recommended_at: Time.current
    )
  end

  private

  attr_reader :user, :client_ip

  def all_locked
    @all_locked ||= Achievement.where(game: user.game).where.not(id: user.achievement_ids)
      .order(difficulty_points: :desc, name: :asc).to_a
  end

  def recommend_last_few
    user.update!(
      recommended_achievement_ids: all_locked.map(&:id),
      recommended_reason: self.class.last_few_reason(all_locked.size),
      recommendations_source_hash: source_hash,
      recommended_at: Time.current
    )
  end

  # Players who got the fallback before it stopped counting as done (September 2026) still had it stored with an
  # up-to-date hash, so they kept getting it back on every calculation until their achievements changed. A stored
  # fallback is never treated as done.
  def self.fallback?(reason) = reason == FALLBACK_WHY

  def self.last_few_reason(count)
    these = count == 1 ? "this one" : "these #{count}"
    "Well, you've unlocked everything else, so there is nothing else for you to unlock apart from #{these}. Good luck!"
  end

  def source_hash
    Digest::SHA256.hexdigest("v#{ALGORITHM_VERSION}:#{user.achievement_ids.sort.join(",")}")
  end

  # A balanced sample across difficulty tiers, not pure top-N-by-difficulty
  # -- capping strictly by points would mean a low-progress player's whole
  # candidate pool came back 100% insane-tier (the hardest achievements
  # are always the highest-scoring ones), leaving the model unable to
  # ever recommend anything "within reach" despite the system prompt
  # explicitly asking for that. An even split per tier keeps the same
  # token-budget cap while actually giving it a spread to choose from.
  #
  # That alone wasn't enough, though: even handed a genuinely balanced
  # pool, the model picked 3 simultaneous top-tier achievements for a
  # 19-achievement beginner who'd never cleared anything past medium --
  # "lean toward what's within reach" is a soft instruction the model is
  # free to ignore. So this also gates which tiers are even eligible,
  # based on the hardest tier the player has actually proven they can
  # clear -- the model can't recommend a tier it never sees.
  #
  # Scoped by game as well as tier -- otherwise a Vic3 player's candidate
  # pool would include every other game's achievements too, since they
  # all share one achievements table.
  #
  # Ties on difficulty_points DESC are broken randomly rather than by
  # insertion order -- difficulty_points is a flat per-tier constant (see
  # Achievement::DIFFICULTY_POINTS), so within a tier EVERY achievement
  # ties, and a stable DB order would mean the same handful of achievements
  # get selected into the pool for every single player, every time (a real
  # bug reported on eu4.jane.berlin: a player noticing the same few
  # achievements recommended community-wide). RANDOM() as the tie-break
  # only kicks in on true ties, so it's a no-op if per-achievement
  # difficulty ever becomes graduated.
  def candidate_pool
    tiers = eligible_tiers
    per_tier = CANDIDATE_LIMIT / tiers.size
    scope = Achievement.where(game: user.game).where.not(id: user.achievement_ids)

    pool = tiers.flat_map { |tier| from_tier(scope, tier, per_tier) }
    # Fewer than 3 left in the window (a player near the end, December 2026): fill from the tiers below it,
    # the closest first, so they still get 3 picks while 3 are left in the whole game.
    below = Achievement::DIFFICULTY_TIERS_ASCENDING.take_while { |tier| tier != tiers.first }.reverse
    below.each do |tier|
      break if pool.size >= 3

      pool += from_tier(scope, tier, per_tier)
    end
    pool
  end

  def from_tier(scope, tier, limit)
    scope.where(difficulty_tier: tier).order(Arel.sql("difficulty_points DESC, RANDOM()")).limit(limit).to_a
  end

  # Everything up to the ceiling (see Achievement.tier_ceiling_for), but
  # only the 3 tiers closest to it -- real bug reported on eu4.jane.berlin:
  # a player who'd unlocked one very_hard achievement got a ceiling of
  # insane (one above their frontier), which used to mean ALL SIX tiers
  # were eligible at once (the range always started at very_easy),
  # diluting the pool with tiers they'd long since cleared and leaving the
  # model free to lean all the way to the top. Trimming to the top 3 keeps
  # the exact same ceiling (so a mid-progress player's normal picks are
  # unchanged) while dropping the irrelevant far-below tiers. A brand new
  # player still gets both their tiers (ceiling 1 means only 2 exist to
  # trim to).
  def eligible_tiers
    Achievement::DIFFICULTY_TIERS_ASCENDING.first(Achievement.tier_ceiling_for(user) + 1).last(3)
  end

  # One retry on an unusable response (not valid JSON, wrong shape, or too
  # few picks matching real achievement ids) -- confirmed live on
  # eu4.jane.berlin that the model occasionally answers with something
  # that parses but doesn't validate, which used to silently drop a player
  # to the generic fallback with nothing logged to say why. Each attempt
  # is a real OpenAI call, so each one consumes a rate-limit slot. A rate
  # limit or an exception is not retried: the former is deliberate, and
  # the latter (missing key, network failure) isn't something an
  # immediate second try fixes.
  def fetch_recommendation(locked)
    last_problem = nil
    last_content = nil
    correction = []

    MAX_ATTEMPTS.times do |index|
      RecommendationRateLimiter.consume!(client_ip)
      last_content = request_content(locked, correction)
      result, last_problem = parse_recommendation(last_content, locked)
      return result if result

      correction = [
        { role: "assistant", content: last_content },
        { role: "user", content: correction_prompt(last_content, last_problem, locked) }
      ]

      Rails.logger.warn(
        "RecommendNextAchievements: unusable AI response for user #{user.id} " \
        "(attempt #{index + 1}/#{MAX_ATTEMPTS}): #{last_problem} -- raw: #{last_content.truncate(RAW_LOG_LIMIT).inspect}"
      )
    end

    report_unusable_response(last_problem, last_content)
    nil
  rescue RecommendationRateLimiter::LimitReached
    # Expected under load, self-heals at midnight -- not worth an alert.
    nil
  rescue StandardError => e
    # Previously swallowed silently, which made a real failure here
    # indistinguishable from "nothing to report" -- confirmed live twice
    # (a player's fallback "why" text with no way to tell what actually
    # broke). Logged and reported so the next occurrence is diagnosable.
    Rails.logger.error("RecommendNextAchievements#fetch_recommendation failed for user #{user.id}: #{e.class}: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry) && Sentry.initialized?
    nil
  end

  def request_content(locked, correction = [])
    response = client.chat.completions.create(
      model: MODEL,
      max_completion_tokens: 900,
      reasoning_effort: "low",
      messages: [
        { role: "system", content: system_prompt },
        { role: "user", content: prompt(locked) },
        *correction
      ]
    )

    response.choices.first.message.content.to_s.strip
      .sub(/\A```(?:json)?\n?/, "").sub(/```\z/, "")
  end

  # Returns [result, nil] on success, or [nil, "why it was unusable"].
  def parse_recommendation(content, locked)
    parsed = JSON.parse(content)
    return [ nil, "JSON was not an object with a \"picks\" array" ] unless parsed.is_a?(Hash) && parsed["picks"].is_a?(Array)

    by_name = locked.index_by(&:steam_api_name)
    ids = parsed["picks"].filter_map { |name| by_name[name]&.id }.uniq.first(3)
    # A hallucinated or duplicate name silently dropping out shouldn't
    # mean settling for fewer than 3 -- treat it as unusable instead
    # (the fallback reliably fills 3 from the real pool) whenever the
    # pool actually had that many to offer.
    needed = [ by_name.size, 3 ].min
    if ids.size < needed
      return [ nil, "only #{ids.size} of #{needed} picks matched real achievement ids (picks: #{parsed["picks"].inspect})" ]
    end

    [ { ids: ids, why: parsed["why"].to_s.strip.presence }, nil ]
  rescue JSON::ParserError => e
    [ nil, "not valid JSON (#{e.message.truncate(120)})" ]
  end

  # Tells the model what was wrong with its last answer, naming any ids it made up, since a plain second ask
  # usually got the same invented id back.
  def correction_prompt(content, problem, locked)
    unknown = unknown_picks(content, locked)
    text = "That answer can't be used: #{problem}."
    text += " These ids are not in the locked list: #{unknown.join(", ")}." if unknown.any?
    "#{text} Pick 3 again, using only exact id values from the locked list, and answer with the JSON object only."
  end

  def unknown_picks(content, locked)
    parsed = JSON.parse(content)
    return [] unless parsed.is_a?(Hash) && parsed["picks"].is_a?(Array)

    known = locked.map(&:steam_api_name)
    parsed["picks"].map(&:to_s).reject { |name| known.include?(name) }
  rescue JSON::ParserError
    []
  end

  def report_unusable_response(problem, content)
    return unless defined?(Sentry) && Sentry.initialized?

    Sentry.capture_message(
      "RecommendNextAchievements gave up after #{MAX_ATTEMPTS} unusable AI responses",
      level: :warning,
      extra: { user_id: user.id, problem: problem, raw_response: content.to_s.truncate(RAW_LOG_LIMIT) }
    )
  end

  # Deliberately does NOT just sort the whole (already tier-balanced)
  # pool by points and take the top 3 -- that always collapses to the
  # single hardest eligible tier, since that tier's achievements always
  # score highest, defeating the spread #candidate_pool just built. Picks
  # at most one per tier instead, favoring the tiers closest to this
  # player's frontier (the LAST eligible tiers, not the first) -- "within
  # reach" means near their actual skill level, not the easiest tier they
  # happen to still be eligible for. Only fills in extra picks from
  # leftovers if fewer than 3 tiers are actually present in the pool.
  #
  # Picks randomly within each tier (#sample) rather than by "highest
  # difficulty_points" -- that's a flat per-tier constant, so every
  # achievement in a tier ties, and a deterministic pick would always
  # surface the same one for every player who hits this fallback.
  def fallback_recommendation(locked)
    by_tier = locked.group_by(&:difficulty_tier)
    ordered_tiers = Achievement::DIFFICULTY_TIERS_ASCENDING & by_tier.keys
    picks = ordered_tiers.last(3).map { |tier| by_tier[tier].sample }
    picks += (locked - picks).sample(3 - picks.size) if picks.size < 3

    {
      ids: picks.first(3).map(&:id),
      why: FALLBACK_WHY
    }
  end

  def system_prompt
    <<~PROMPT.strip
      You suggest which Steam achievements a #{user.game_config[:name]} player
      should chase next. You'll get their already-unlocked achievements and
      a list of locked ones (each with a name, description, and a difficulty
      rating from the game's wiki: very_easy, easy, medium, hard, very_hard,
      insane). Pick exactly 3 locked achievements that are the most
      meaningful next steps for this specific player. Favor ones that build
      on what they've already unlocked (similar mechanics, strategies or regions) over
      a random assortment, and lean toward achievements that are actually
      within reach rather than only the hardest ones.
      At most 2 of the 3 may be about the same country or region, so the picks are not all in one corner of the map.

      Respond with ONLY a JSON object of this exact shape, no markdown, no
      other text:
      {"picks": ["id1", "id2", "id3"], "why": "..."}

      "picks" is exactly 3 strings, each the exact "id" value of a chosen
      achievement from the locked list. "why" is ONE short sentence, written
      to the player directly, explaining why these three make sense as
      their next steps together (not one clause per achievement, and not
      2-3 sentences, one concise sentence only).
      Write "why" in plain words: no em dashes, no en dashes, no double hyphens and no semicolons. Use commas or a full stop instead.
    PROMPT
  end

  def prompt(locked)
    unlocked = user.achievements.order(difficulty_points: :desc).limit(CANDIDATE_LIMIT).pluck(:name)

    <<~PROMPT
      Achievements I've already unlocked (their #{[ unlocked.size, CANDIDATE_LIMIT ].min} hardest, out of #{user.achievement_ids.size} total):
      #{unlocked.presence&.join("\n") || "(none yet)"}

      Locked achievements to choose from:
      #{locked.map { |a| "id: #{a.steam_api_name} | #{a.name} | #{a.description} | difficulty: #{a.difficulty_tier}" }.join("\n")}

      Pick 3.
    PROMPT
  end

  def client
    @client ||= OpenAI::Client.new(api_key: ENV.fetch("OPENAI_API_KEY"))
  end
end
