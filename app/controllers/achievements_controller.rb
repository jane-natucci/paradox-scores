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

  def show
    @achievement = Achievement.where(game: current_game[:slug]).find(params[:id])
    @unlock_count = @achievement.user_achievements.count
    @unlocks = @achievement.user_achievements.includes(:user).order(unlocked_at: :desc).limit(UNLOCKS_LIMIT)
  end
end
