# Public, like Result -- any visitor's unlocked achievements are already
# derivable from their public Steam profile (a prerequisite for using this
# tool at all), so there's no extra privacy surface in letting anyone view
# anyone else's profile by id, same as results are already publicly
# shareable by id.
class ProfileController < ApplicationController
  # How many registered users (of THIS game) have each achievement, plus
  # the total to compare against -- shown in the tooltip ("123/824
  # players"). Computed with one grouped query per game rather than one
  # COUNT per achievement, and cached: this is the same for every visitor
  # of a given game regardless of whose wall they're on, and doesn't need
  # to be fresher than a few minutes old.
  UNLOCK_STATS_CACHE_EXPIRY = 10.minutes

  def show
    # Scoped to the current subdomain's game, not just any id -- a User
    # row's id is unique across all games sharing this DB, but the
    # wiki/achievements-app links this page renders (see ApplicationHelper)
    # are built from current_game (the subdomain), not from the profile
    # being viewed -- showing a different game's user here would silently
    # attach the wrong game's wiki links to their achievements.
    # Falls back to legacy_id for a migrated eu4 user whose old id collides
    # with an unrelated row already using that same number in this shared,
    # multi-game table -- keeps pre-migration eu4.jane.berlin/profile/N
    # links resolving to the exact wall they always did, with no redirect
    # (see MigrateEu4Data).
    @profile_user = User.find_by(id: params[:id], game: current_game[:slug]) ||
                     User.find_by!(game: current_game[:slug], legacy_id: params[:id])
    @latest_result = Result.where(steam_id: @profile_user.steam_id, game: current_game[:slug]).order(created_at: :desc).first
    @achievements = Achievement.where(game: current_game[:slug])
                                .order(Arel.sql("COALESCE(difficulty_points, points) DESC"), name: :asc)
    @unlocked_at_by_achievement_id = @profile_user.user_achievements.pluck(:achievement_id, :unlocked_at).to_h

    @total_registered_users, @unlock_count_by_achievement_id = Rails.cache.fetch("profile/unlock_stats/#{current_game[:slug]}", expires_in: UNLOCK_STATS_CACHE_EXPIRY) do
      [
        User.where(game: current_game[:slug]).count,
        UserAchievement.joins(:achievement).where(achievements: { game: current_game[:slug] }).group(:achievement_id).count
      ]
    end
  end
end
