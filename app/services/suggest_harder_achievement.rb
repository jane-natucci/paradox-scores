# Picks 3 locked achievements from the single difficulty tier just above
# what RecommendNextAchievements already offers -- an explicit "show me
# something harder" action, not run automatically alongside the normal
# recommendations (see ResultsController#harder). Cached on the user row
# the same way, but there's no source-hash short-circuit here: this only
# ever runs when a player deliberately asks for it, so there's no "did
# their unlocked set change" check to skip redundant work.
class SuggestHarderAchievement
  # gpt-5-mini was switched off by OpenAI in December 2026. Its successor takes reasoning_effort "low" or "none", not "minimal".
  MODEL = "gpt-5.4-mini"
  # A single tier's worth of candidates, not the multi-tier spread
  # RecommendNextAchievements needs -- no tier-balancing problem to solve
  # here, so a much smaller cap keeps the prompt cheap.
  CANDIDATE_LIMIT = 20

  # Whether the "Suggest something harder" button is worth showing (December 2026). Not when everything below the
  # hardest tier is already unlocked (the recommendations already come from the top), and not when the harder
  # tier has nothing left, where the button could only answer "nothing harder".
  def self.worth_offering_for?(result)
    user = User.find_by(game: result.game, steam_id: result.steam_id)
    user.present? && worth_offering?(user)
  end

  def self.worth_offering?(user)
    locked = Achievement.where(game: user.game).where.not(id: user.achievement_ids)
    hardest = Achievement::DIFFICULTY_TIERS_ASCENDING.last
    return false unless locked.where.not(difficulty_tier: hardest).exists?

    locked.where(difficulty_tier: new(user, client_ip: nil).send(:harder_tier)).exists?
  end

  def self.call(user, client_ip:)
    new(user, client_ip: client_ip).call
  end

  def initialize(user, client_ip:)
    @user = user
    @client_ip = client_ip
  end

  def call
    locked = candidate_pool(harder_tier)

    result = if locked.any?
      fetch_recommendation(locked) || fallback_recommendation(locked)
    else
      { ids: [], why: no_harder_tier_message }
    end

    user.update!(harder_achievement_ids: result[:ids], harder_reason: result[:why])
    result
  end

  private

  attr_reader :user, :client_ip

  # One tier above the player's own proven frontier -- deliberately NOT
  # "one beyond RecommendNextAchievements' ceiling" (that ceiling is
  # already frontier + 1, so stacking another +1 on top of it meant
  # "harder" always skipped an entire tier the player had never touched).
  # Floored at 0 so a total beginner's "harder" is still a real, reachable
  # step up rather than very_easy.
  #
  # Clamped at the top instead of going out of range once the frontier
  # already sits at the hardest tier -- unlocking even a single
  # insane-tier achievement would otherwise make this nil, showing
  # "nothing harder left" even with plenty of other insane-tier
  # achievements still locked. "Nothing harder" should mean the tier
  # itself is exhausted (#call's locked.any? check), not just reached.
  def harder_tier
    ascending = Achievement::DIFFICULTY_TIERS_ASCENDING
    frontier = [ Achievement.furthest_tier_index_for(user), 0 ].max
    ascending[[ frontier + 1, ascending.size - 1 ].min]
  end

  # Ties on difficulty_points DESC are broken randomly -- see the same
  # comment on RecommendNextAchievements#candidate_pool. Since every
  # achievement in a tier is tied (flat per-tier constant), a stable DB
  # order would always surface the same CANDIDATE_LIMIT achievements for
  # this tier, for every player. Scoped to the player's own game, same as
  # RecommendNextAchievements#candidate_pool.
  def candidate_pool(tier)
    Achievement.where(game: user.game).where.not(id: user.achievement_ids)
      .where(difficulty_tier: tier)
      .order(Arel.sql("difficulty_points DESC, RANDOM()"))
      .limit(CANDIDATE_LIMIT)
  end

  # Distinguishes "cleared every achievement in this game, period" from
  # "just cleared the hardest tier, but easier ones are still sitting
  # unlocked" -- the former is a genuine completionist milestone and
  # deserves congratulating, not the same flat "tier exhausted" copy.
  def no_harder_tier_message
    if user.achievement_ids.size >= Achievement.where(game: user.game).count
      "You've unlocked every achievement in the game -- there's nothing left to chase. Congratulations!"
    else
      "You're already being offered achievements from the hardest tier -- there's nothing harder left to suggest."
    end
  end

  def fetch_recommendation(locked)
    RecommendationRateLimiter.consume!(client_ip)

    response = client.chat.completions.create(
      model: MODEL,
      max_completion_tokens: 900,
      reasoning_effort: "low",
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
    ids = parsed["picks"].filter_map { |name| by_name[name]&.id }.uniq.first(3)
    # A hallucinated or duplicate name silently dropping out shouldn't
    # mean settling for fewer than 3 -- fall back instead (which reliably
    # fills 3 from the real pool) whenever the pool actually had that many
    # to offer.
    return nil if ids.size < [ by_name.size, 3 ].min

    { ids: ids, why: parsed["why"].to_s.strip.presence }
  rescue RecommendationRateLimiter::LimitReached, StandardError
    nil
  end

  # Picks randomly rather than by "highest difficulty_points" -- that's a
  # flat per-tier constant here (all candidates are from the same single
  # tier), so a deterministic sort would always surface the same 3.
  def fallback_recommendation(locked)
    {
      ids: locked.to_a.sample(3).map(&:id),
      why: "These are from the next tier up -- a real step up from your usual recommendations."
    }
  end

  def system_prompt
    <<~PROMPT.strip
      You suggest which Steam achievements a #{user.game_config[:name]} player
      should chase next, specifically for a player who explicitly asked to
      see something harder than their usual recommendations. You'll get
      their already-unlocked achievements and a list of locked ones, all
      from one single difficulty tier (each with a name, description, and
      that difficulty rating). Pick exactly 3 locked achievements that are
      the most meaningful next steps for this specific player. Favor ones
      that build on what they've already unlocked (similar mechanics,
      strategies or regions) over a random assortment.
      At most 2 of the 3 may be about the same country or region, so the picks are not all in one corner of the map.

      Respond with ONLY a JSON object of this exact shape, no markdown, no
      other text:
      {"picks": ["id1", "id2", "id3"], "why": "..."}

      "picks" is exactly 3 strings, each the exact "id" value of a chosen
      achievement from the locked list. "why" is ONE short sentence, written
      to the player directly, explaining why these three make sense as a
      harder next challenge together (not one clause per achievement, and
      not 2-3 sentences, one concise sentence only).
      Write "why" in plain words: no em dashes, no en dashes, no double hyphens and no semicolons. Use commas or a full stop instead.
    PROMPT
  end

  def prompt(locked)
    unlocked = user.achievements.order(difficulty_points: :desc).limit(CANDIDATE_LIMIT).pluck(:name)

    <<~PROMPT
      Achievements I've already unlocked (their #{[ unlocked.size, CANDIDATE_LIMIT ].min} hardest, out of #{user.achievement_ids.size} total):
      #{unlocked.presence&.join("\n") || "(none yet)"}

      Locked achievements to choose from (all from the #{locked.first.difficulty_tier} tier):
      #{locked.map { |a| "id: #{a.steam_api_name} | #{a.name} | #{a.description} | difficulty: #{a.difficulty_tier}" }.join("\n")}

      Pick 3.
    PROMPT
  end

  def client
    @client ||= OpenAI::Client.new(api_key: ENV.fetch("OPENAI_API_KEY"))
  end
end
