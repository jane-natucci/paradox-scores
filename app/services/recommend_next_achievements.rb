# Picks 3 locked achievements for a user to chase next, based on what
# they've already unlocked. Cached on the user row and only recomputed
# when their unlocked-achievement set actually changes (see #call).
class RecommendNextAchievements
  MODEL = "gpt-5-mini"
  # A game's full achievement list can run several hundred entries;
  # sending every locked one (with description) would run several
  # thousand prompt tokens per call regardless of how complete the
  # player's own profile was. Capping the candidate pool (see
  # #candidate_pool, which spreads this across difficulty tiers rather
  # than just taking the hardest N) keeps this bounded.
  CANDIDATE_LIMIT = 60

  def self.call(user, client_ip:)
    new(user, client_ip: client_ip).call
  end

  def initialize(user, client_ip:)
    @user = user
    @client_ip = client_ip
  end

  def call
    return if source_hash == user.recommendations_source_hash

    locked = candidate_pool
    result = locked.any? ? (fetch_recommendation(locked) || fallback_recommendation(locked)) : { ids: [], why: nil }

    user.update!(
      recommended_achievement_ids: result[:ids],
      recommended_reason: result[:why],
      recommendations_source_hash: source_hash,
      recommended_at: Time.current
    )
  end

  private

  attr_reader :user, :client_ip

  def source_hash
    Digest::SHA256.hexdigest(user.achievement_ids.sort.join(","))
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
  def candidate_pool
    tiers = eligible_tiers
    per_tier = CANDIDATE_LIMIT / tiers.size
    scope = Achievement.where(game: user.game).where.not(id: user.achievement_ids)

    tiers.flat_map { |tier| scope.where(difficulty_tier: tier).order(difficulty_points: :desc).limit(per_tier).to_a }
  end

  # DIFFICULTY_TIERS_ASCENDING is easiest-first, so "furthest" below means
  # "hardest tier this player has proven they can clear".
  #
  # A brand new player (furthest -1, nothing unlocked yet) still gets
  # very_easy+easy rather than very_easy only -- the "at least one tier
  # above their frontier" rule already covers everyone else, this just
  # keeps a total-beginner recommendation from being a single flat tier.
  def eligible_tiers
    ascending = Achievement::DIFFICULTY_TIERS_ASCENDING
    # An unlocked achievement can have a nil difficulty_tier (no wiki match
    # yet, or the wiki still marks it "uc") -- ascending.index(nil) is also
    # nil, which would blow up the plain #max below (Integer <=> nil).
    # filter_map drops those rather than letting them break the "furthest
    # tier cleared" calculation for everything else the player unlocked.
    furthest = user.achievements.pluck(:difficulty_tier).filter_map { |tier| ascending.index(tier) }.max || -1
    ceiling = [ [ furthest + 1, 1 ].max, ascending.size - 1 ].min

    ascending.first(ceiling + 1)
  end

  def fetch_recommendation(locked)
    RecommendationRateLimiter.consume!(client_ip)

    response = client.chat.completions.create(
      model: MODEL,
      max_completion_tokens: 900,
      reasoning_effort: "minimal",
      messages: [
        { role: "system", content: system_prompt },
        { role: "user", content: prompt(locked) }
      ]
    )

    content = response.choices.first.message.content.to_s.strip
      .sub(/\A```(?:json)?\n?/, "").sub(/```\z/, "")
    parsed = JSON.parse(content)
    return nil unless parsed.is_a?(Hash) && parsed["picks"].is_a?(Array)

    by_name = locked.index_by(&:steam_api_name)
    ids = parsed["picks"].filter_map { |name| by_name[name]&.id }.first(3)
    return nil if ids.empty?

    { ids: ids, why: parsed["why"].to_s.strip.presence }
  rescue RecommendationRateLimiter::LimitReached, StandardError
    nil
  end

  def fallback_recommendation(locked)
    {
      ids: locked.sort_by { |achievement| -achievement.difficulty_points }.first(3).map(&:id),
      why: "These are the hardest achievements within your reach, so unlocking them will boost your score the most."
    }
  end

  def system_prompt
    <<~PROMPT.strip
      You suggest which Steam achievements a #{user.game_config[:name]} player
      should chase next. You'll get their already-unlocked achievements and
      a list of locked ones (each with a name, description, and a difficulty
      rating from the game's wiki: very_easy, easy, medium, hard, very_hard,
      insane). Pick exactly 3 locked achievements that are the most
      meaningful next steps for this specific player — favor ones that build
      on what they've already unlocked (same region/mechanic/strategy) over
      a random assortment, and lean toward achievements that are actually
      within reach rather than only the hardest ones.

      Respond with ONLY a JSON object of this exact shape, no markdown, no
      other text:
      {"picks": ["id1", "id2", "id3"], "why": "..."}

      "picks" is exactly 3 strings, each the exact "id" value of a chosen
      achievement from the locked list. "why" is ONE short sentence, written
      to the player directly, explaining why these three make sense as
      their next steps together (not one clause per achievement, and not
      2-3 sentences -- one concise sentence only).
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
