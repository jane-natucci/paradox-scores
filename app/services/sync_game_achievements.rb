# Refreshes one game's Achievement rows (names/descriptions/icons/global
# rarity) from Steam, then recomputes that game's `points`. Run via
# `bin/rails games:sync_achievements[vic3]` (or with no arg to loop every
# game in Game::ALL) on a recurring cron -- rarity drifts slowly, so this
# only needs to run periodically, not on every request.
class SyncGameAchievements
  # Steam's GetSchemaForGame API returns icon URLs on this domain, which
  # Valve has at least partially retired -- confirmed live: every EU5
  # achievement 404s there (all 75, a newly-added game), while every
  # other game here still resolves fine (older games Akamai apparently
  # kept serving). Scoped to EU5 only, as an experiment, rather than a
  # blanket rewrite -- we couldn't confirm the replacement domain is a
  # permanent Valve migration rather than a temporary state, so this
  # limits the risk to the one game that's actually broken and has
  # nothing to lose. A 40-sample spot check found zero cases of the new
  # domain breaking an already-working icon. Add more slugs here only
  # once they're confirmed broken the same way -- don't rewrite a game
  # whose icons already work. Victoria 3 joined when the 11 achievements of
  # its update 1.15 404ed there; all 152 of its icons resolve on the new one.
  # Hearts of Iron IV joined when 3 newly added achievements 404ed there; all
  # 296 of its icons checked resolve on the new one. Crusader Kings III joined
  # when 30 of its 218 icons 404ed there (seen on pdxscore.com, 2026-12-22);
  # all 218 resolve on the new one. Stellaris joined when it was added (2026-12-23):
  # 30 of its 452 icons 404ed there, all 452 resolve on the new one.
  ICON_CDN_REWRITE_SLUGS = %w[eu5 vic3 hoi4 ck3 stellaris].freeze
  DEAD_ICON_CDN_PREFIX = "https://steamcdn-a.akamaihd.net/steamcommunity/public/images/apps/"
  LIVE_ICON_CDN_PREFIX = "https://shared.akamai.steamstatic.com/community_assets/images/apps/"

  MIN_GLOBAL_PERCENT = 0.1
  TOTAL_POINTS = 9999
  # A flat per-achievement floor added on top of the rarity weight, so
  # scores reward breadth of unlocks (not just the rarest few) -- a purely
  # rarity-weighted curve made even a substantial player's score look
  # thin, since most of anyone's unlocks are the more common achievements.
  # Rarer achievements still count for meaningfully more (this only
  # compresses the range, doesn't flatten it), see SyncGameAchievementsTest.
  FLAT_BONUS = 2

  def self.call(game)
    new(game).call
  end

  # An icon URL moved off the dead CDN domain for a game confirmed broken there,
  # otherwise unchanged. Also used by Result, whose frozen snapshots still carry
  # the URLs Steam gave at the time they were calculated.
  def self.live_icon_url(url, slug)
    return url unless ICON_CDN_REWRITE_SLUGS.include?(slug)
    return url unless url&.start_with?(DEAD_ICON_CDN_PREFIX)

    url.sub(DEAD_ICON_CDN_PREFIX, LIVE_ICON_CDN_PREFIX)
  end

  def initialize(game)
    @game = game
  end

  def call
    sync_schema_and_percentages!
    recompute_points!
  end

  private

  attr_reader :game

  def normalize_icon_url(url)
    self.class.live_icon_url(url, game[:slug])
  end

  def sync_schema_and_percentages!
    schema_achievements = Steam::UserStats.game_schema(game[:steam_app_id])
      .dig("availableGameStats", "achievements") || []
    percentages = Steam::UserStats.achievement_percentages(game[:steam_app_id])
      .index_by { |entry| entry["name"] }

    now = Time.current

    schema_achievements.each do |entry|
      achievement = Achievement.find_or_initialize_by(game: game[:slug], steam_api_name: entry["name"])
      # Steam takes days to publish percentages for a new DLC's achievements. Don't wait for them: such an
      # achievement counts as 0% (the rarest tier) until it has one, and a row keeps the last value it got.
      percent = percentages[entry["name"]]&.fetch("percent")&.to_f || achievement.global_percent.to_f
      achievement.name = entry["displayName"]
      achievement.description = entry["description"]
      achievement.icon_url = normalize_icon_url(entry["icon"])
      achievement.icon_gray_url = normalize_icon_url(entry["icongray"])
      achievement.global_percent = percent
      achievement.rarity_tier = Achievement.rarity_tier_for(percent)
      achievement.synced_at = now
      achievement.save!
    end
  end

  # Scoped to this game only -- otherwise recomputing one game's rarity
  # weights would pull every OTHER game's achievements into the same
  # normalization pool, since they all share the achievements table.
  def recompute_points!
    weights = Achievement.where(game: game[:slug]).pluck(:id, :global_percent).to_h do |id, percent|
      [ id, FLAT_BONUS + -Math.log([ percent.to_f, MIN_GLOBAL_PERCENT ].max / 100.0) ]
    end
    total_weight = weights.values.sum
    return if total_weight.zero?

    weights.each do |id, weight|
      points = [ (TOTAL_POINTS * weight / total_weight).round, 1 ].max
      Achievement.where(id: id).update_all(points: points)
    end
  end
end
