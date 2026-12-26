# Tells my phone (through ntfy) that somebody calculated a score, or that a visit to a player's year page brought
# their score up to date (often somebody clicking a soulmate, December 2026). Generic text only --
# the game and the score, no player name or link (see Ntfy for why). Does nothing when
# ntfy isn't set up, or if the result has gone.
class NotifyNewResultWorker
  include Sidekiq::Job

  sidekiq_options queue: :default, retry: 3

  def perform(result_id, source = "calculated")
    return unless Ntfy.configured?

    result = Result.find_by(id: result_id) or return
    game = Game.find_by_subdomain(result.game)
    game_name = game ? game[:short_name] || game[:name] : result.game
    title = source == "visit" ? "🔄 #{game_name} score refreshed by a visit" : "📊 New #{game_name} score"

    Ntfy.publish(title: title, message: "#{result.score} (#{result.tier_name})")
  end

  # Called right after a calculation: only for a result that was really just created
  # (a recalculation with nothing new reuses the previous one), and never for mine.
  # Queues the phone push and the jane.berlin bell entry (RingBellForResultWorker).
  # A failed notification must never fail the calculation.
  def self.enqueue_for(result, owner_steam_ids:, visit: false)
    return unless result.previously_new_record?
    return if owner_steam_ids.include?(result.steam_id)

    args = visit ? [ result.id, "visit" ] : [ result.id ]
    perform_async(*args)
    RingBellForResultWorker.perform_async(*args)
  rescue StandardError => error
    Rails.logger.warn("New result push not queued: #{error.class}: #{error.message}")
  end
end
