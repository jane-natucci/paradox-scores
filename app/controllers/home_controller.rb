require "ostruct"

class HomeController < ApplicationController
  RECENT_RESULTS_LIMIT = 8

  def index
    if current_user
      RecommendNextAchievements.call(current_user, client_ip: client_ip)
      # NULLS LAST -- see AchievementsController#show's comment for why a
      # plain `order(unlocked_at: :desc)` is wrong here (Postgres sorts
      # NULL unlocked_at, from Steam unlocks with no reported timestamp,
      # FIRST in descending order by default).
      @history = current_user.user_achievements.includes(:achievement)
                              .order(Arel.sql("unlocked_at DESC NULLS LAST")).map do |user_achievement|
        achievement = user_achievement.achievement
        OpenStruct.new(
          name: achievement.name,
          icon_url: achievement.icon_url,
          rarity_tier: achievement.rarity_tier,
          points: achievement.points,
          difficulty_tier: achievement.difficulty_tier,
          difficulty_points: achievement.difficulty_points,
          steam_api_name: achievement.steam_api_name,
          unlocked_at: user_achievement.unlocked_at
        )
      end
    else
      @recent_results = Result.current_scoring.where(game: current_game[:slug]).order(created_at: :desc).limit(RECENT_RESULTS_LIMIT)
      @sample_results = sample_results
    end
  end

  private

  SAMPLE_TOP_SCORERS = 2

  # The examples under the login form, a small carousel: the game's sample player (Game::ALL) and its top
  # scorers, each with a different score, as their latest results. They stay current as people recalculate.
  # None for games without a sample player.
  def sample_results
    sample_id = current_game[:sample_steam_id] or return []

    top_ids = []
    seen_scores = []
    User.where(game: current_game[:slug]).where.not(steam_id: sample_id).where("score > 0").order(score: :desc)
        .limit(20).pluck(:steam_id, :score).each do |steam_id, score|
      next if seen_scores.include?(score)

      top_ids << steam_id
      seen_scores << score
      break if top_ids.size == SAMPLE_TOP_SCORERS
    end

    [ sample_id, *top_ids ].filter_map do |steam_id|
      Result.current_scoring.where(game: current_game[:slug], steam_id: steam_id).order(created_at: :desc).first
    end
  end
end
