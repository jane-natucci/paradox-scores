# A public, per-achievement info page (#21) -- name, description, wiki
# difficulty link, and who's unlocked it -- modeled on achievements.jane.berlin's
# own AchievementsController#show but deliberately simpler for now (no
# comments). Scoped to current_game the same way Result/User/Leaderboard
# already are: Achievement rows are shared across every game in this app
# (one "achievements" table, distinguished by the game column), so an id
# alone isn't enough to know it belongs on the subdomain being viewed.
class AchievementsController < ApplicationController
  # Popular achievements could otherwise unlock-list into the thousands --
  # same reasoning as RECENT_RESULTS_LIMIT/ACHIEVEMENT_WALL_LIMIT elsewhere
  # in this app: cap the query, not just the render.
  UNLOCKS_LIMIT = 50

  # Every achievement of this game, for the search box that opens on "f" (see
  # achievement_search_controller.js). Public data, same as the show page, and the
  # same for every visitor of a game, so browsers may keep it a while (private on
  # purpose: one CDN cache entry must never serve another game's list).
  def index
    expires_in 10.minutes
    achievements = Achievement.where(game: current_game[:slug]).order(:name).map do |achievement|
      { id: achievement.id, name: achievement.name, description: achievement.description,
        icon_url: achievement.icon_url, tier: helpers.achievement_tier_label(achievement) }
    end
    render json: achievements
  end

  def show
    @achievement = Achievement.where(game: current_game[:slug]).find(params[:id])
    @unlock_count = @achievement.user_achievements.count
    @tracking_user = verified_user
    @tracked = @tracking_user&.tracked_achievements&.exists?(achievement_id: @achievement.id)
    @unlocked_by_you = @tracking_user&.user_achievements&.exists?(achievement_id: @achievement.id)
    # Steam doesn't always report an unlock timestamp (older/legacy unlocks
    # commonly come back with unlocktime 0 -- see SyncUserSteamAchievements),
    # leaving unlocked_at null for an otherwise perfectly real unlock.
    # Plain `order(unlocked_at: :desc)` would put those NULLs FIRST
    # (Postgres's default for DESC) -- confirmed live: exactly how a
    # timestamp-less unlock ended up displayed at the very top of this
    # list. Explicit NULLS LAST instead.
    @unlocks = @achievement.user_achievements.includes(:user)
                            .order(Arel.sql("unlocked_at DESC NULLS LAST")).limit(UNLOCKS_LIMIT)
  end
end
