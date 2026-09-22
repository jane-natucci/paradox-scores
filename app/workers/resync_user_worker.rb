# One Steam re-sync for one user, enqueued by EnqueueActiveUserResyncsWorker.
# Deliberately does NOT call Result.snapshot_or_reuse or touch Result at
# all -- creating a public Result row per resynced user is what flooded
# the results feed with what looked like a wave of simultaneous activity
# that never actually happened (see git history). This only ever updates
# user_achievements/User#score via SyncUserSteamAchievements.
#
# Any error other than Steam::SteamError is left to raise -- Sidekiq's own
# retry (with backoff) and Sentry's automatic Sidekiq integration handle
# it, visible in the Sidekiq Web UI (mounted at /sidekiq) rather than a
# hand-rolled counts hash.
class ResyncUserWorker
  include Sidekiq::Job
  include SteamRetryable

  sidekiq_options queue: :default

  def perform(user_id)
    user = User.find_by(id: user_id)
    return unless user

    with_steam_retry { SyncUserSteamAchievements.call(user) }
  rescue Steam::SteamError
    # Profile's "Game details" privacy setting isn't Public (or the
    # account's gone private/deleted since they last visited) -- nothing
    # to retry, same reasoning as SessionsController's identical rescue.
    # Leave synced_at as-is; they'll be re-enqueued next cycle.
  end
end
