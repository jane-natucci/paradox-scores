class ResultsController < ApplicationController
  include SteamRetryable

  def index
    @results = Result.where(game: current_game[:slug]).order(created_at: :desc)
  end

  def show
    # Falls back to legacy_id for a migrated eu4 result whose old id
    # collides with an unrelated row already using that same number in
    # this shared, multi-game table -- keeps pre-migration
    # eu4.jane.berlin/results/N links resolving to the exact row they
    # always did, with no redirect (see MigrateEu4Data).
    @result = Result.find_by(id: params[:id]) || Result.find_by!(game: current_game[:slug], legacy_id: params[:id])
    # The user this result was snapshotted from may since have been
    # deleted (Result rows are permanent, independent of User) -- in that
    # case there's simply no profile to link the header's name/avatar to.
    @result_owner = User.find_by(steam_id: @result.steam_id, game: @result.game)
  end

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

    if current_user_owns_result?(result)
      outcome = SuggestHarderAchievement.call(current_user, client_ip: client_ip)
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
    return redirect_to(result_path(result)) unless current_user_owns_result?(result)

    with_steam_retry { SyncUserSteamAchievements.call(current_user) }
    RecommendNextAchievements.call(current_user, client_ip: client_ip)

    redirect_to result_path(Result.snapshot(current_user))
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
