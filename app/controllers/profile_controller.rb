require "ostruct"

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
    @profile_user = User.find_by!(id: params[:id], game: current_game[:slug])
    @latest_result = Result.where(steam_id: @profile_user.steam_id, game: current_game[:slug]).order(created_at: :desc).first
    @achievements = Achievement.where(game: current_game[:slug])
                                .order(Arel.sql("COALESCE(difficulty_points, points) DESC"), name: :asc)
    @unlocked_at_by_achievement_id = @profile_user.user_achievements.pluck(:achievement_id, :unlocked_at).to_h
    # The owner's choice (WallsController): every achievement, or unlocked only.
    @wall_achievements = if @profile_user.wall_unlocked_only
      @achievements.select { |achievement| @unlocked_at_by_achievement_id.key?(achievement.id) }
    else
      @achievements
    end
    @tracked = @profile_user.tracked_achievements.includes(:achievement).to_a
    @follower_count = @profile_user.follower_links.count
    @following_them = verified_user && verified_user != @profile_user && verified_user.follows.exists?(followed_id: @profile_user.id)

    # This profile's own unlock history, most recent first, scoped to
    # current_game only -- deliberately the opposite of the homepage's
    # cross-game "Recent unlocks" (#20). The homepage wants to broadcast
    # "the whole project is active"; a player's own profile shouldn't
    # push cross-game noise at them, just what they've personally
    # unlocked in the game whose site they're actually on. Built from
    # @achievements (already loaded for the wall above) rather than a
    # new query -- OpenStruct so it fits home/_history's existing
    # shape (achievement.rb has no unlocked_at column of its own,
    # same reason HomeController's own @history does this).
    @unlock_history = @achievements.filter_map do |achievement|
      unlocked_at = @unlocked_at_by_achievement_id[achievement.id]
      next unless unlocked_at

      OpenStruct.new(
        name: achievement.name,
        icon_url: achievement.icon_url,
        rarity_tier: achievement.rarity_tier,
        points: achievement.points,
        difficulty_tier: achievement.difficulty_tier,
        difficulty_points: achievement.difficulty_points,
        steam_api_name: achievement.steam_api_name,
        unlocked_at: unlocked_at
      )
    end.sort_by { |item| -item.unlocked_at.to_i }

    @total_registered_users, @unlock_count_by_achievement_id = Rails.cache.fetch("profile/unlock_stats/#{current_game[:slug]}", expires_in: UNLOCK_STATS_CACHE_EXPIRY) do
      [
        User.where(game: current_game[:slug]).count,
        UserAchievement.joins(:achievement).where(achievements: { game: current_game[:slug] }).group(:achievement_id).count
      ]
    end
  end
end
