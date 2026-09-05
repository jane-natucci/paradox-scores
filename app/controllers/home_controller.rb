require "ostruct"

class HomeController < ApplicationController
  RECENT_RESULTS_LIMIT = 8

  def index
    if current_user
      RecommendNextAchievements.call(current_user, client_ip: client_ip)
      @history = current_user.user_achievements.includes(:achievement).order(unlocked_at: :desc).map do |user_achievement|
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
      @recent_results = Result.where(game: current_game[:slug]).order(created_at: :desc).limit(RECENT_RESULTS_LIMIT)
    end
  end
end
