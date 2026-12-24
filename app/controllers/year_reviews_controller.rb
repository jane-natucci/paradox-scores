# "Your 2026 in EU4": a player's year (YearInReview) and their Paradox soulmates (Soulmates), at
# /results/:id/:year. Public like the result pages, so it can be shared.
class YearReviewsController < ApplicationController
  include ResultOfThisGame
  include SteamRetryable

  FIRST_YEAR = 2010
  # Opening the page checks Steam for new unlocks first (like "Request recalculation"), but at most this often
  # per player, so visitors and bots opening the same page don't call Steam each time.
  REFRESH_EVERY = 1.hour

  def show
    year = params[:year].to_i
    raise ActionController::RoutingError, "No such year" unless year.between?(FIRST_YEAR, Date.current.year)

    result = find_result_of_this_game(params[:id]) or return
    refresh_from_steam(result)
    # One page per player and year, always from their newest calculation: an old result's link
    # opens the newest one's page.
    latest = Result.current_scoring.where(game: result.game, steam_id: result.steam_id).order(created_at: :desc).first
    return redirect_to result_year_path(latest, year) if latest && latest != result

    @review = YearInReview.new(result, year)
    @soulmates = Soulmates.for(result)
    # Their profiles, where you can follow them after signing in through Steam.
    @soulmate_users = User.where(game: result.game, steam_id: @soulmates.map { |match| match.result.steam_id }).index_by(&:steam_id)
    @followed_user_ids = verified_user ? verified_user.follows.where(followed: @soulmate_users.values).pluck(:followed_id).to_set : Set.new
  end

  private

  # Re-syncs the player's unlocks and saves a new result if anything changed (the redirect to the newest
  # result above then shows it). Anything going wrong, like a profile whose game details aren't public,
  # just leaves the page showing the last calculation.
  def refresh_from_steam(result)
    owner = User.find_by(game: result.game, steam_id: result.steam_id)
    return if owner.nil? || owner.synced_at&.after?(REFRESH_EVERY.ago)

    with_steam_retry { SyncUserSteamAchievements.call(owner, playtime: false) }
    RecommendNextAchievements.call(owner, client_ip: client_ip)
    NotifyNewResultWorker.enqueue_for(Result.snapshot_or_reuse(owner), owner_steam_ids: OWNER_STEAM_IDS)
  rescue Steam::SteamError
    nil
  rescue StandardError => error
    Sentry.capture_exception(error)
  end
end
