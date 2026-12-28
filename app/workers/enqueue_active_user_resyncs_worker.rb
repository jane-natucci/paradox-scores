# Once a day (see config/sidekiq.yml), refreshes from Steam the players who came by in the last week, so the
# leaderboard, their profile and their tracked achievements show unlocks they made since, without them having
# to press Calculate again. Calculating, signing in or opening a year page already refreshes on the spot.
#
# It used to run every 5 minutes for everyone "synced in the last 14 days". The refresh itself counted as a
# sync, so nobody ever dropped out: by December 2026 that was 1,229 players about four times an hour, some
# 140,000 Steam requests a day, and Steam blocked the server. Now only real visits count (User#last_seen_at),
# and the day's refreshes are spread over most of an hour instead of all at once.
class EnqueueActiveUserResyncsWorker
  include Sidekiq::Job

  sidekiq_options queue: :default

  SEEN_WITHIN = 7.days
  SPREAD_OVER = 55.minutes

  def perform
    user_ids = User.where(last_seen_at: SEEN_WITHIN.ago..).order(:id).pluck(:id)
    gap = SPREAD_OVER / [ user_ids.size, 1 ].max

    user_ids.each_with_index do |user_id, index|
      ResyncUserWorker.perform_in(gap * index, user_id)
    end
  end
end
