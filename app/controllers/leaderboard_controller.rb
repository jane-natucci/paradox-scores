# Ported from eu4's own LeaderboardController (see eu4/app/controllers/
# leaderboard_controller.rb) -- DIFFICULTY_SCORING_CUTOFF is intentionally
# dropped here: it exists there only to filter out eu4's real users with
# stale pre-difficulty-switch scores, which this shared umbrella app has
# none of for any game.
class LeaderboardController < ApplicationController
  # Recomputed at most once an hour -- loading every unlock ever recorded
  # for every qualifying user just to keep 5 each (see below) was pulling
  # 60k+ rows and taking over a second, on every single request, on eu4's
  # own data. An hour of staleness after someone syncs is an easy trade.
  CACHE_EXPIRY = 1.hour

  def index
    @users, @recent_unlocks_by_user_id, @latest_result_by_steam_id = Rails.cache.fetch("leaderboard/index/#{current_game[:slug]}", expires_in: CACHE_EXPIRY) do
      users = User.where(game: current_game[:slug]).where("score > 0").order(score: :desc).to_a

      # A DB-side top-5-per-user (via ROW_NUMBER) instead of pulling every
      # unlock ever recorded for these users and truncating in Ruby --
      # confirmed on eu4's production data: 61k rows / ~1s down to ~2k
      # rows / ~0.15s.
      ranked = UserAchievement
        .joins(:achievement)
        .select("user_achievements.*, ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY unlocked_at DESC) AS rn")
        .where(user_id: users.map(&:id))
        .where(achievements: { game: current_game[:slug] })
      recent_unlocks_by_user_id = UserAchievement
        .from(ranked, :user_achievements)
        .where("rn <= 5")
        .order(unlocked_at: :desc)
        .includes(:achievement)
        .group_by(&:user_id)

      # One row per steam_id (their most recent Result) via DISTINCT ON,
      # rather than loading every Result they've ever had just to keep
      # the newest -- same reasoning as the ROW_NUMBER query above. Scoped
      # by game too: steam_id alone isn't unique across games sharing
      # this DB.
      latest_result_by_steam_id = Result.where(steam_id: users.map(&:steam_id), game: current_game[:slug])
                                         .select("DISTINCT ON (steam_id) *")
                                         .order(:steam_id, created_at: :desc)
                                         .index_by(&:steam_id)

      [ users, recent_unlocks_by_user_id, latest_result_by_steam_id ]
    end
  end
end
