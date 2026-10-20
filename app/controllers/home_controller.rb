require "ostruct"

class HomeController < ApplicationController
  RECENT_RESULTS_LIMIT = 8
  # On. It was switched off on 2026-10-01 because the logged-out homepage
  # (login form + Recently calculated + Recent unlocks) felt crowded with
  # all three at once, and switched back on for now on 2026-10-19. The
  # feature itself is untouched either way: while this is false the unlocks
  # are just not assigned or rendered. Set it to false to hide them again.
  SHOW_RECENT_UNLOCKS = true
  # How many unlock rows show before "Show more" reveals the rest.
  RECENT_UNLOCKS_VISIBLE_LIMIT = 10
  # "Show more" only ever reveals what's already loaded -- bounded by
  # time (the last two weeks), not full pagination -- with a hard cap
  # underneath that in case an unusually active fortnight would otherwise
  # render an enormous page.
  RECENT_UNLOCKS_WINDOW = 2.weeks
  RECENT_UNLOCKS_MAX = 100
  # Per-game cache key -- matches LeaderboardController/ProfileController's
  # own cache-key pattern, required since this is one shared process/cache
  # store across every game subdomain. Short expiry (unlike the
  # leaderboard's 1 hour) since the whole point of this feed is to read
  # as current activity.
  RECENT_UNLOCKS_CACHE_EXPIRY = 5.minutes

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
      if SHOW_RECENT_UNLOCKS
        @recent_unlocks = Rails.cache.fetch("home/recent_unlocks/#{current_game[:slug]}", expires_in: RECENT_UNLOCKS_CACHE_EXPIRY) do
          recent_unlocks
        end
      end
    end
  end

  private

  # Individual achievement unlocks for current_game only, newest first --
  # was deliberately cross-game (every live game's unlocks, mixed
  # together) so the homepage would read as "this whole project is
  # active," but that made a visitor's own game look quieter than it
  # actually is, buried under other games' activity. Scoped like
  # everything else this controller/app renders now.
  #
  # Plain hashes via #pluck (one query, no per-row N+1 -- same reasoning
  # as LeaderboardController's own queries), not ActiveRecord objects, but
  # a relative achievement_path now that every row is guaranteed to belong
  # to current_game (see AchievementsController#show, scoped the same way
  # on the receiving end).
  def recent_unlocks
    rows = UserAchievement
      .joins(:user, :achievement)
      .where(achievements: { game: current_game[:slug] })
      .where(unlocked_at: RECENT_UNLOCKS_WINDOW.ago..)
      .order(Arel.sql("user_achievements.unlocked_at DESC"))
      .limit(RECENT_UNLOCKS_MAX)
      .pluck(
        Arel.sql(<<~SQL)
          achievements.id, achievements.name, achievements.icon_url,
          users.display_name, user_achievements.unlocked_at
        SQL
      )

    rows.map do |achievement_id, achievement_name, icon_url, display_name, unlocked_at|
      {
        achievement_path: achievement_path(achievement_id),
        achievement_name: achievement_name,
        icon_url: icon_url,
        display_name: display_name,
        unlocked_at: unlocked_at
      }
    end
  end
end
