# One-off backfill: syncs + snapshots every eu4 user who either never
# completed a sync (score 0, synced_at nil -- typically because
# SessionsController#create already saves the User row before attempting
# the sync, so a private "Game details" profile or any other sync failure
# leaves a permanent score-0 shell behind) or whose score is still frozen
# under eu4's old rarity-based scoring (synced before the wiki-difficulty
# cutover). Both groups are invisible/misleading on the leaderboard today
# -- the first because score is 0, the second because their number isn't
# comparable to everyone else's difficulty-based score.
#
# Expect a meaningful chunk of the never-synced group to fail again with
# the exact same Steam::SteamError (private profile) that left them
# stranded the first time -- that's not a bug in this script, it's the
# real, permanent reason they're stuck. The previously-synced group
# should succeed at a much higher rate (they synced fine once already).
class BackfillEu4Results
  include SteamRetryable

  # eu4's own historical cutover from Steam-rarity to wiki-difficulty
  # scoring (see the old LeaderboardController::DIFFICULTY_SCORING_CUTOFF
  # this app intentionally dropped -- dropped as a *display* filter, but
  # the underlying stale scores are still real and worth fixing here).
  DIFFICULTY_SCORING_CUTOFF = Time.zone.parse("2026-09-04 17:43:16 +0200")

  # Steam's API is fronted by Akamai and edge-denies aggressively under
  # bulk/scripted-looking traffic (see SteamRetryable) -- spacing requests
  # out like a real, if fast, human clicking "recalculate" repeatedly
  # keeps the failure rate down versus firing 700+ requests back to back.
  DELAY_BETWEEN_USERS = 2.seconds

  def self.call(dry_run: true)
    new(dry_run: dry_run).call
  end

  def initialize(dry_run:)
    @dry_run = dry_run
  end

  def call
    # No explicit .order needed -- find_each below already iterates in
    # ascending primary-key order by default (and ignores/warns on a
    # redundant custom order anyway).
    users = User.where(game: "eu4")
                 .where("synced_at IS NULL OR synced_at < ?", DIFFICULTY_SCORING_CUTOFF)

    stats = { attempted: 0, succeeded: 0, failed_private_profile: 0, failed_other: 0 }

    users.find_each do |user|
      stats[:attempted] += 1

      unless @dry_run
        begin
          with_steam_retry { SyncUserSteamAchievements.call(user) }
          # A distinct synthetic "IP" per user, not a shared constant --
          # RecommendationRateLimiter caps at 20 calls/day per IP (an
          # anti-abuse measure for one real visitor hammering the
          # endpoint), which a fixed IP would hit after the 20th user and
          # silently fail the rest of the batch. The global daily cap
          # still applies as normal.
          RecommendNextAchievements.call(user, client_ip: "backfill-eu4-#{user.id}")
          Result.snapshot(user)
          stats[:succeeded] += 1
        rescue Steam::SteamError
          stats[:failed_private_profile] += 1
        rescue StandardError => error
          stats[:failed_other] += 1
          Rails.logger.warn("BackfillEu4Results: user #{user.id} (steam_id #{user.steam_id}) failed: #{error.class}: #{error.message}")
        end

        sleep(DELAY_BETWEEN_USERS) unless Rails.env.test?
      end
    end

    stats
  end
end
