# Keeps recently-active users' Steam achievements/results from going
# stale between visits -- ResultsController#recalculate is the only
# other place this app re-syncs a user's Steam data, and it only runs
# when that specific user clicks "Recalculate" themselves. Without this,
# someone who doesn't come back to click it just sees an increasingly
# outdated Result forever, even though their real Steam unlocks keep
# changing (reported live: a Result 17 hours stale because nothing had
# re-synced the user since it was taken).
#
# Scoped to users synced within ACTIVE_WINDOW, not every user ever --
# someone who hasn't looked at this in months doesn't need a fresh Steam
# API call every single day forever. Run via `bin/rails
# users:resync_active` on a daily cron, same pattern as
# games:sync_achievements/refresh_achievement_catalogs.
class ResyncActiveUsers
  include SteamRetryable

  ACTIVE_WINDOW = 30.days
  # A fixed synthetic IP for RecommendationRateLimiter's per-IP daily cap
  # -- once this cron's own recommend calls hit that cap on a busy day,
  # remaining users just fall back to the non-AI pick (RecommendNextAchievements'
  # own existing degrade-gracefully behavior), same as a real visitor
  # would see under load.
  CRON_CLIENT_IP = "cron-resync-active-users"

  def self.call
    new.call
  end

  def call
    synced = 0
    unchanged = 0
    failed = 0

    User.where("synced_at >= ?", ACTIVE_WINDOW.ago).find_each do |user|
      previous_score = user.score
      with_steam_retry { SyncUserSteamAchievements.call(user) }

      if user.score == previous_score
        unchanged += 1
        next
      end

      RecommendNextAchievements.call(user, client_ip: CRON_CLIENT_IP)
      Result.snapshot(user)
      synced += 1
    rescue Steam::SteamError
      # Profile's "Game details" privacy setting isn't Public -- the same
      # permanent condition ResultsController#recalculate itself rescues.
      # Nothing to retry; just skip until the player fixes it themselves.
      failed += 1
    rescue StandardError => e
      Sentry.capture_exception(e) if defined?(Sentry) && Sentry.initialized?
      failed += 1
    end

    { synced: synced, unchanged: unchanged, failed: failed }
  end
end
