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
    @users, @recent_unlocks_by_user_id, @latest_result_id_by_steam_id =
      Rails.cache.fetch("leaderboard/index/#{current_game[:slug]}", expires_in: CACHE_EXPIRY) do
        # Caches plain hashes/arrays, not ActiveRecord objects -- caching
        # full model instances (their previous shape) meant every cache
        # hit had to Marshal-deserialize an entire object graph (hundreds
        # of Users plus their associated achievements/results), which took
        # several seconds on its own even though the underlying queries
        # run in ~0.2s (see #15). Plain data marshals/unmarshals near-
        # instantly by comparison.
        users = User.where(game: current_game[:slug]).where("score > 0").order(score: :desc)
                     .pluck(:id, :steam_id, :display_name, :avatar_url, :score)
                     .map { |id, steam_id, display_name, avatar_url, score| { id:, steam_id:, display_name:, avatar_url:, score: } }

        # A DB-side top-5-per-user (via ROW_NUMBER) instead of pulling every
        # unlock ever recorded for these users and truncating in Ruby --
        # confirmed on eu4's production data: 61k rows / ~1s down to ~2k
        # rows / ~0.15s. Selects only the columns the view needs (rather
        # than user_achievements.* + an .includes(:achievement)) and reads
        # them back as plain hashes via the connection directly, so no
        # ActiveRecord model gets instantiated at all.
        ranked_sql = UserAchievement
          .joins(:achievement)
          .where(user_id: users.pluck(:id))
          .where(achievements: { game: current_game[:slug] })
          .select(
            "user_achievements.user_id AS user_id",
            "achievements.icon_url AS icon_url",
            "achievements.name AS name",
            "achievements.steam_api_name AS steam_api_name",
            "ROW_NUMBER() OVER (PARTITION BY user_achievements.user_id ORDER BY user_achievements.unlocked_at DESC) AS rn"
          ).to_sql
        recent_unlocks_by_user_id = ActiveRecord::Base.connection
          .select_all("SELECT user_id, icon_url, name, steam_api_name FROM (#{ranked_sql}) ranked WHERE rn <= 5 ORDER BY user_id")
          .map(&:symbolize_keys)
          .group_by { |row| row[:user_id] }

        # One row per steam_id (their most recent Result's id) via DISTINCT
        # ON, rather than loading every Result they've ever had just to
        # keep the newest -- same reasoning as the ROW_NUMBER query above.
        # Scoped by game too: steam_id alone isn't unique across games
        # sharing this DB. Only the id is needed (result_path accepts a
        # plain id), not the whole Result.
        latest_result_sql = Result.where(steam_id: users.pluck(:steam_id), game: current_game[:slug])
                                   .select("DISTINCT ON (steam_id) steam_id, id")
                                   .order(:steam_id, created_at: :desc)
                                   .to_sql
        latest_result_id_by_steam_id = ActiveRecord::Base.connection.select_all(latest_result_sql)
                                                           .each_with_object({}) { |row, h| h[row["steam_id"]] = row["id"] }

        [ users, recent_unlocks_by_user_id, latest_result_id_by_steam_id ]
      end
  end
end
