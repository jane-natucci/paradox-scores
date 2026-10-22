# Pulls a user's achievement unlocks (for their own game -- see User#game)
# from Steam, upserts UserAchievement rows, and recomputes their score from
# Achievement#difficulty_points (each game's wiki's editor-assessed
# difficulty, backfilled by AssignAchievementDifficulty -- switched from
# Steam rarity after real feedback that rarity is a poor proxy for
# difficulty, e.g. an obscure-but-easy achievement outscoring a
# common-but-hard one). Runs synchronously on login/refresh — one Steam API
# call, fast enough for the request cycle.
class SyncUserSteamAchievements
  # playtime: false skips the second Steam call (hours played), for the background refresh.
  def self.call(user, playtime: true)
    new(user, playtime: playtime).call
  end

  def initialize(user, playtime: true)
    @user = user
    @playtime = playtime
  end

  def call
    player_stats = Steam::UserStats.player_achievements(user.game_config[:steam_app_id], user.steam_id)
    unlocked = Array(player_stats["achievements"]).select { |entry| entry["achieved"].to_i == 1 }
                                                   .index_by { |entry| entry["apiname"] }

    # Scoped by game as well as steam_api_name -- that's only unique
    # within a game now that every game's achievements share one table.
    achievements_by_api_name = Achievement.where(game: user.game, steam_api_name: unlocked.keys).index_by(&:steam_api_name)

    unlocked_achievement_ids = unlocked.filter_map do |api_name, entry|
      achievement = achievements_by_api_name[api_name]
      next unless achievement

      unlocked_at = entry["unlocktime"].to_i.positive? ? Time.zone.at(entry["unlocktime"].to_i) : nil

      user_achievement = UserAchievement.find_or_initialize_by(user: user, achievement: achievement)
      user_achievement.unlocked_at = unlocked_at
      user_achievement.save! if user_achievement.new_record? || user_achievement.changed?

      achievement.id
    end

    user.user_achievements.where.not(achievement_id: unlocked_achievement_ids).delete_all

    user.update!(
      score: Achievement.where(id: unlocked_achievement_ids).sum(:difficulty_points),
      synced_at: Time.current
    )

    SyncUserPlaytime.call(user) if @playtime
  end

  private

  attr_reader :user
end
