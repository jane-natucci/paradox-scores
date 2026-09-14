# Refreshes one game's Achievement rows (names/descriptions/icons/global
# rarity) from Steam, then recomputes that game's `points`. Run via
# `bin/rails games:sync_achievements[vic3]` (or with no arg to loop every
# game in Game::ALL) on a recurring cron -- rarity drifts slowly, so this
# only needs to run periodically, not on every request.
class SyncGameAchievements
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

  def initialize(game)
    @game = game
  end

  def call
    sync_schema_and_percentages!
    recompute_points!
  end

  private

  attr_reader :game

  def sync_schema_and_percentages!
    schema_achievements = Steam::UserStats.game_schema(game[:steam_app_id])
      .dig("availableGameStats", "achievements") || []
    percentages = Steam::UserStats.achievement_percentages(game[:steam_app_id])
      .index_by { |entry| entry["name"] }

    now = Time.current

    schema_achievements.each do |entry|
      next unless percentages.key?(entry["name"])

      percent = percentages[entry["name"]]["percent"].to_f
      achievement = Achievement.find_or_initialize_by(game: game[:slug], steam_api_name: entry["name"])
      achievement.name = entry["displayName"]
      achievement.description = entry["description"]
      achievement.icon_url = entry["icon"]
      achievement.icon_gray_url = entry["icongray"]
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
