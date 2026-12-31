# "Your 2026 in EU4": a player's year (YearInReview) and their Paradox soulmates (Soulmates), at
# /results/:id/:year. Public like the result pages, so it can be shared.
class YearReviewsController < ApplicationController
  include ResultOfThisGame
  include SteamRetryable

  FIRST_YEAR = 2010
  # Opening the page checks Steam for new unlocks first (like "Request recalculation"), but at most this often
  # per player, so visitors and bots opening the same page don't call Steam each time. Bots don't refresh at all:
  # they just see the last calculation (see #person?).
  REFRESH_EVERY = 1.hour

  def show
    year = params[:year].to_i
    raise ActionController::RoutingError, "No such year" unless year.between?(FIRST_YEAR, Date.current.year)

    result = find_result_of_this_game(params[:id]) or return
    refresh_from_steam(result) if person?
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

  # A browser, not a bot. Crawlers that name themselves are caught by their user agent (Crawler). Others claim to
  # be plain Chrome but leave out the Sec-Fetch-Site header every current browser sends: from 27 December 2026 such
  # visits, about 1,700 a day from rotating addresses in one cloud range, were behind almost every "refreshed by a
  # visit" score. jane-berlin counts the same visits as automated for the same reason (PageView#fetch_metadata).
  def person?
    !Crawler.match?(request.user_agent) && request.headers["Sec-Fetch-Site"].present?
  end

  # Saves a new result when the player's unlocks changed since their last one (the redirect to the newest
  # result above then shows it). Their unlocks come from Steam, asked here at most once an hour per player;
  # recent visitors are also re-synced once a day in the background (EnqueueActiveUserResyncsWorker), which is why the
  # comparison runs even when this skipped Steam. A profile whose game details aren't public, or Steam
  # failing, just leaves the last calculation.
  def refresh_from_steam(result)
    owner = User.find_by(game: result.game, steam_id: result.steam_id) or return
    owner.seen!
    sync_from_steam(owner) unless owner.synced_at&.after?(REFRESH_EVERY.ago)
    latest = Result.where(game: owner.game, steam_id: owner.steam_id).order(created_at: :desc).first
    return if latest && latest.unlocked_count == owner.achievements.count

    RecommendNextAchievements.call(owner, client_ip: client_ip)
    NotifyNewResultWorker.enqueue_for(Result.snapshot_or_reuse(owner), owner_steam_ids: OWNER_STEAM_IDS, visit: true)
  rescue StandardError => error
    Sentry.capture_exception(error)
  end

  def sync_from_steam(owner)
    with_steam_retry { SyncUserSteamAchievements.call(owner, playtime: false) }
  rescue Steam::SteamError
    nil
  end
end
