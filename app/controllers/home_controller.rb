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
      @sample_results = SampleResults.for_game(current_game[:slug])
    end
  end
end
