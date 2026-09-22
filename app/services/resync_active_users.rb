# Periodically re-syncs a small batch of recently-active users' Steam
# achievement data (see SyncUserSteamAchievements) so the homepage's
# cross-game "Recent unlocks" feed (UserAchievement.recent_cross_game)
# shows genuinely new activity without requiring a visitor to show up and
# trigger it themselves -- confirmed live: without this, a user's data
# there just goes stale forever once they stop visiting.
#
# Deliberately does NOT call Result.snapshot_or_reuse or touch Result at
# all -- that's exactly what the previous version of this class got
# wrong (its cron was fully removed after a live incident, see
# cool-fish.yml's ansible history, though the class itself was kept
# around for a future redesign -- this is that redesign): creating a new
# public Result row per resynced user flooded the results feed with what
# looked like a wave of simultaneous activity that never actually
# happened. This only ever updates user_achievements/User#score, neither
# of which is itself publicly rendered anywhere as "an event just
# happened".
#
# Ordered oldest-synced-first (not "N most recently active" every single
# run) so repeated runs naturally rotate through the whole active set
# over time -- each successful sync bumps synced_at forward, so the same
# handful of users won't monopolize every run while others never get
# touched.
class ResyncActiveUsers
  include SteamRetryable

  # Confirmed live: with the old BATCH_SIZE of 20 (every 20 minutes, see
  # cool-fish.yml), the eligible pool (953 users synced within 14 days,
  # a lot of that from EU4's one-time migration into this app rather
  # than organic daily activity) would take ~16 hours to fully rotate
  # through -- a real player's fresh unlock could sit unsynced here for
  # hours after already showing on achievements.jane.berlin (which syncs
  # independently, on its own trigger). Each Steam call is roughly 1-2s,
  # so 150 comfortably finishes well inside one 20-minute cron interval.
  BATCH_SIZE = 150
  ACTIVE_WINDOW = 14.days

  def self.call
    new.call
  end

  def call
    counts = { synced: 0, unchanged: 0, failed: 0 }

    users_to_resync.each do |user|
      counts[resync(user)] += 1
    end

    counts
  end

  private

  def users_to_resync
    User.where.not(synced_at: nil)
        .where(synced_at: ACTIVE_WINDOW.ago..)
        .order(synced_at: :asc)
        .limit(BATCH_SIZE)
  end

  def resync(user)
    previous_score = user.score
    with_steam_retry { SyncUserSteamAchievements.call(user) }
    user.reload.score == previous_score ? :unchanged : :synced
  rescue Steam::SteamError
    # Profile's "Game details" privacy setting isn't Public (or the
    # account's gone private/deleted since they last visited) -- nothing
    # to retry or alert on, same reasoning as SessionsController's
    # identical rescue. Just leave synced_at as-is; they'll age back to
    # the front of the next run's batch and get tried again.
    :failed
  rescue StandardError => error
    Sentry.capture_exception(error)
    :failed
  end
end
