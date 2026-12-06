class ResultsController < ApplicationController
  include SteamRetryable

  def index
    @results = Result.current_scoring.where(game: current_game[:slug]).order(created_at: :desc)
  end

  def show
    @result = Result.find(params[:id])
    # Every game's Results share one table/id-space -- a result id that
    # happens to belong to a DIFFERENT game (typed/guessed, or an old link
    # to the wrong subdomain) would otherwise render here as if it were
    # current_game's own, since nothing above actually checked that.
    # Bounce to the correct subdomain instead of silently showing it.
    unless @result.game == current_game[:slug]
      # Result#game has no DB/model-level constraint tying it to a real
      # game slug -- resolve it through Game.find_by_subdomain (the same
      # lookup current_game itself goes through) rather than interpolating
      # it directly, so a corrupted/unexpected value 404s instead of ever
      # building a redirect to an arbitrary host.
      game = Game.find_by_subdomain(@result.game) or raise ActionController::RoutingError, "Unknown game: #{@result.game}"
      # allow_other_host: safe -- game[:slug] just came from that fixed,
      # known-good lookup above, never straight from @result.game/params.
      return redirect_to "https://#{game[:slug]}.jane.berlin#{result_path(@result)}", allow_other_host: true
    end

    # The user this result was snapshotted from may since have been
    # deleted (Result rows are permanent, independent of User) -- in that
    # case there's simply no profile to link the header's name/avatar to.
    @result_owner = User.find_by(steam_id: @result.steam_id, game: @result.game)
    # Only worth offering a recalculation if something could actually
    # come out different -- unlocked_count is a reliable stand-in for
    # "the exact same achievement set" (see Result.snapshot_or_reuse):
    # Steam achievements only ever get unlocked, never revoked, so an
    # unchanged count means the underlying set hasn't changed either.
    # Checked against the already-synced live count, not a fresh Steam
    # call just to decide whether to show a button.
    @has_new_achievements_since_result = @result_owner && @result_owner.achievements.count != @result.unlocked_count
  end

  # Explicit "suggest something harder" action -- only ever runs when
  # requested (see SuggestHarderAchievement), never automatically
  # alongside the normal recommendations. Restricted to the result's own
  # owner (see #owner_or_redirect) -- results are public/shareable, so without
  # this check any visitor opening someone else's link could trigger AI calls and
  # mutate their result.
  def harder
    result = Result.find(params[:id])
    owner = owner_or_redirect(result, "Look up your Steam profile first.") or return

    outcome = SuggestHarderAchievement.call(owner, client_ip: client_ip)
    result.populate_harder!(outcome[:ids], outcome[:why])

    redirect_to result_path(result)
  end

  # Re-syncs achievements from Steam and recomputes recommendations for
  # this result's steam_id, then redirects to a fresh, shareable snapshot.
  # Restricted to the result's own owner, same as #harder.
  def recalculate
    result = Result.find(params[:id])
    owner = owner_or_redirect(result, "Look up your Steam profile first to recalculate.") or return

    with_steam_retry { SyncUserSteamAchievements.call(owner) }
    RecommendNextAchievements.call(owner, client_ip: client_ip)

    new_result = Result.snapshot_or_reuse(owner)
    NotifyNewResultWorker.enqueue_for(new_result, owner_steam_ids: OWNER_STEAM_IDS)
    redirect_to result_path(new_result)
  rescue Steam::SteamError
    # See SessionsController#create's identical rescue -- same cause
    # (the profile's "Game details" privacy setting isn't Public).
    redirect_to result_path(result), alert: "Could not refresh that profile: its Steam \"Game details\" privacy " \
                                             "setting isn't Public. Go to your Steam profile -> Edit Profile -> " \
                                             "Privacy Settings and set Game details to Public, then try again."
  rescue StandardError => error
    Sentry.capture_exception(error)
    redirect_to result_path(result), alert: "Could not refresh that profile right now."
  end

  private

  # Recalculating and asking for something harder are open to whoever looked this profile up in this
  # browser or signed in through Steam as it (current_user_owns_result?), not to Steam sign-ins alone:
  # asking people to sign in again just to refresh a score put too many of them off. That adds no power --
  # looking a profile up already runs the same sync and recommendations, with the same rate limits -- and a
  # result opened from somebody else's link still can't be acted on by a visitor who hasn't looked that
  # profile up.
  #
  # The player the result belongs to, or nil after a redirect has been issued (to the front page for a
  # visitor who has looked nothing up; back to the result for somebody else or a player who no longer exists).
  def owner_or_redirect(result, sign_in_message)
    unless current_user_owns_result?(result)
      if current_user || verified_steam?
        redirect_to result_path(result), alert: "Only the player this result belongs to can do that.", status: :see_other
      else
        redirect_to root_path, alert: sign_in_message, status: :see_other
      end
      return nil
    end

    User.find_by(game: result.game, steam_id: result.steam_id) || (redirect_to(result_path(result)) && nil)
  end
end
