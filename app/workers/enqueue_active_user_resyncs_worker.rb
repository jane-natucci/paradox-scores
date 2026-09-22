# Runs every 5 minutes (see config/sidekiq.yml) in the dedicated
# paradox-scores-sidekiq container, fanning out one ResyncUserWorker job
# per eligible user rather than looping through Steam calls in-process --
# Sidekiq's own worker pool (concurrency: 10, matching achievements'
# proven setup) then processes those concurrently, so the homepage's
# cross-game "Recent unlocks" feed (UserAchievement.recent_cross_game)
# shows real activity without requiring a visitor to show up.
#
# Replaces the old cron + `docker exec` + sequential-loop design (see git
# history for ResyncActiveUsers) -- that ran a fresh full-Rails-boot
# process inside the same container serving live web traffic, sharing its
# memory limit, and processed one user at a time.
class EnqueueActiveUserResyncsWorker
  include Sidekiq::Job

  sidekiq_options queue: :default

  ACTIVE_WINDOW = 14.days
  BATCH_SIZE = 1000

  def perform
    User.where.not(synced_at: nil)
        .where(synced_at: ACTIVE_WINDOW.ago..)
        .order(synced_at: :asc)
        .limit(BATCH_SIZE)
        .pluck(:id)
        .each { |user_id| ResyncUserWorker.perform_async(user_id) }
  end
end
