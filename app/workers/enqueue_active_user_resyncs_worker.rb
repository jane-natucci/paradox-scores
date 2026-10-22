# Runs every 5 minutes (see config/sidekiq.yml) in the dedicated
# paradox-scores-sidekiq container, fanning out one ResyncUserWorker job
# per eligible user rather than looping through Steam calls in-process --
# Sidekiq's own worker pool then processes those concurrently, so the homepage's
# cross-game "Recent unlocks" feed (UserAchievement.recent_cross_game)
# shows real activity without requiring a visitor to show up.
#
# Replaces the old cron + `docker exec` + sequential-loop design (see git
# history for ResyncActiveUsers) -- that ran a fresh full-Rails-boot
# process inside the same container serving live web traffic, sharing its
# memory limit, and processed one user at a time.
#
# It only queues what the workers can finish. It used to queue 1,000 users every 5
# minutes whatever was already waiting, while the workers get through about 700 in
# that time, and the same oldest-synced users were queued again before their first
# job had run: by 2026-10-22 there were 2.3 million jobs waiting, hours behind, and
# everything else in the queue (the phone pings) waited behind them. Now:
# - the refreshes have their own queue (ResyncUserWorker::QUEUE), served after
#   "default", so nothing else waits for them;
# - a run queues only as many users as there is room for (MAX_PENDING minus what is
#   already waiting);
# - a user is marked when queued (User#resync_queued_at) and not queued again for
#   QUEUED_FOR, whether or not the job has run yet.
class EnqueueActiveUserResyncsWorker
  include Sidekiq::Job

  sidekiq_options queue: :default

  ACTIVE_WINDOW = 14.days
  MAX_PENDING = 1000
  QUEUED_FOR = 15.minutes

  # Refresh jobs waiting right now.
  def self.pending
    Sidekiq::Queue.new(ResyncUserWorker::QUEUE).size
  end

  def perform
    room = MAX_PENDING - self.class.pending
    return if room <= 0

    now = Time.current
    ids = User.where.not(synced_at: nil)
              .where(synced_at: ACTIVE_WINDOW.ago..)
              .where("resync_queued_at IS NULL OR resync_queued_at < ?", now - QUEUED_FOR)
              .order(synced_at: :asc)
              .limit(room)
              .pluck(:id)
    return if ids.empty?

    User.where(id: ids).update_all(resync_queued_at: now)
    ResyncUserWorker.perform_bulk(ids.map { |id| [ id ] })
  end
end
