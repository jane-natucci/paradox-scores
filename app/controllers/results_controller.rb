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

  # Both this and #recalculate need a verified Steam sign-in (see
  # ApplicationController#verified_owns_result?), not just a pasted profile URL.
  #
  # Explicit "suggest something harder" action -- only ever runs when
  # requested (see SuggestHarderAchievement), never automatically
  # alongside the normal recommendations. Restricted to the result's own
  # owner -- results are public/shareable, so without this check any
  # visitor opening someone else's link could trigger AI calls and mutate
  # their result. Uses current_user (not a fresh User.find_by(steam_id:)
  # lookup) since current_user_owns_result? already proved they're the
  # same record.
  def harder
    result = Result.find(params[:id])
    return unless require_verified_owner!(result)

    if verified_user
      outcome = SuggestHarderAchievement.call(verified_user, client_ip: client_ip)
      result.populate_harder!(outcome[:ids], outcome[:why])
    end

    redirect_to result_path(result)
  end

  # Re-syncs achievements from Steam and recomputes recommendations for
  # this result's steam_id, then redirects to a fresh, shareable snapshot.
  # Restricted to the result's own owner, same as #harder -- results are
  # public/shareable, so without this check any visitor opening someone
  # else's link could force a re-sync and a new Result on their behalf.
  def recalculate
    result = Result.find(params[:id])
    return unless require_verified_owner!(result)
    return redirect_to(result_path(result)) unless verified_user

    with_steam_retry { SyncUserSteamAchievements.call(verified_user) }
    RecommendNextAchievements.call(verified_user, client_ip: client_ip)

    redirect_to result_path(Result.snapshot_or_reuse(verified_user))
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
end
