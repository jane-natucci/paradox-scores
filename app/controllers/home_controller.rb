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
  SAMPLE_POOL = 10

  # The examples under the login form, a small carousel: the game's sample player (Game::ALL) first, then two of
  # the top 10 scorers, a different two each day (the same all day, for everyone). Each shows their latest result,
  # and only results with recommendations: one without them (an old bug) would make a poor example. No two of
  # the top scorers have the same score. None for games without a sample player.
  def sample_results
    sample_id = current_game[:sample_steam_id] or return []

    pool = []
    seen_scores = []
    User.where(game: current_game[:slug]).where.not(steam_id: sample_id).where("score > 0").order(score: :desc)
        .limit(SAMPLE_POOL * 3).pluck(:steam_id, :score).each do |steam_id, score|
      next if seen_scores.include?(score)

      result = latest_featurable_result(steam_id) or next
      pool << result
      seen_scores << score
      break if pool.size == SAMPLE_POOL
    end

    todays = pool.shuffle(random: Random.new(Date.current.jd)).first(SAMPLE_TOP_SCORERS).sort_by { |result| -result.score }
    [ latest_featurable_result(sample_id), *todays ].compact
  end

  def latest_featurable_result(steam_id)
    latest = Result.current_scoring.where(game: current_game[:slug], steam_id: steam_id).order(created_at: :desc).first
    latest if latest&.recommended_snapshot.present?
  end
end
