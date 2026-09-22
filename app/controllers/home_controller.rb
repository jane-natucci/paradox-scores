require "ostruct"

class HomeController < ApplicationController
  RECENT_RESULTS_LIMIT = 10
  # How many unlock rows show before "Show more" -- kept equal to
  # RECENT_RESULTS_LIMIT so the two homepage columns read as a matched
  # pair (#20).
  RECENT_UNLOCKS_VISIBLE_LIMIT = 10
  # "Show more" only ever reveals what's already loaded -- bounded by
  # time (the last two weeks), not full pagination -- with a hard cap
  # underneath that in case an unusually active fortnight would otherwise
  # render an enormous page.
  RECENT_UNLOCKS_WINDOW = 2.weeks
  RECENT_UNLOCKS_MAX = 100
  # This feed is identical for every visitor of every game's subdomain
  # (cross-game by design -- see #recent_cross_game_unlocks), so it's
  # cached under one shared key rather than per-game like
  # LeaderboardController's own cache: recomputing the same query
  # separately for each subdomain would be pure waste. Short expiry
  # (unlike the leaderboard's 1 hour) since the whole point of this
  # feed is to read as current activity.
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
      @recent_results = Result.where(game: current_game[:slug]).order(created_at: :desc).limit(RECENT_RESULTS_LIMIT)
      @recent_unlocks = Rails.cache.fetch("home/recent_unlocks", expires_in: RECENT_UNLOCKS_CACHE_EXPIRY) do
        recent_cross_game_unlocks
      end
    end
  end

  private

  # Individual achievement unlocks across every live game, newest first --
  # deliberately NOT scoped to current_game, unlike everything else this
  # controller/app renders. The homepage wants to read as "this whole
  # project is active," which showing only current_game's own trickle of
  # unlocks wouldn't convey nearly as well as the real, combined activity
  # across all 6 games.
  #
  # Plain hashes with absolute cross-subdomain URLs, not ActiveRecord
  # objects or this app's usual relative achievement_path/profile_path --
  # an achievement/profile rendered here can belong to a DIFFERENT game
  # than the one currently being viewed, and both of those routes are
  # scoped to current_game on the receiving end (see AchievementsController#show,
  # ProfileController#show), so a relative link would 404 for any
  # cross-game row. Selected columns directly via #pluck, one query, no
  # per-row N+1 -- same reasoning as LeaderboardController's own queries.
  def recent_cross_game_unlocks
    rows = UserAchievement
      .joins(:user, :achievement)
      .where(achievements: { game: Game::LIVE_SLUGS })
      .where(unlocked_at: RECENT_UNLOCKS_WINDOW.ago..)
      .order(Arel.sql("user_achievements.unlocked_at DESC"))
      .limit(RECENT_UNLOCKS_MAX)
      .pluck(
        Arel.sql(<<~SQL)
          achievements.id, achievements.game, achievements.name, achievements.icon_url,
          users.id, users.display_name, users.avatar_url, user_achievements.unlocked_at
        SQL
      )

    rows.map do |achievement_id, game_slug, achievement_name, icon_url, user_id, display_name, avatar_url, unlocked_at|
      {
        achievement_url: "https://#{game_slug}.jane.berlin/achievements/#{achievement_id}",
        achievement_name: achievement_name,
        icon_url: icon_url,
        profile_url: "https://#{game_slug}.jane.berlin/profile/#{user_id}",
        display_name: display_name,
        avatar_url: avatar_url,
        game_abbreviation: ApplicationHelper::GAME_ABBREVIATIONS.fetch(game_slug, game_slug),
        unlocked_at: unlocked_at
      }
    end
  end
end
