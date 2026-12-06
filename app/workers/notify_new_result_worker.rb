# Tells my phone (through ntfy) that somebody calculated a score. Generic text only --
# the game and the score, no player name or link (see Ntfy for why). Does nothing when
# ntfy isn't set up, or if the result has gone.
class NotifyNewResultWorker
  include Sidekiq::Job

  sidekiq_options queue: :default, retry: 3

  def perform(result_id)
    return unless Ntfy.configured?

    result = Result.find_by(id: result_id) or return
    game = Game.find_by_subdomain(result.game)
    game_name = game ? game[:short_name] || game[:name] : result.game

    Ntfy.publish(title: "📊 New #{game_name} score", message: "#{result.score} (#{result.tier_name})")
  end

  # Called right after a calculation: only for a result that was really just created
  # (a recalculation with nothing new reuses the previous one), and never for mine.
  # Queues the phone push and the jane.berlin bell entry (RingBellForResultWorker).
  # A failed notification must never fail the calculation.
  def self.enqueue_for(result, owner_steam_ids:)
    return unless result.previously_new_record?
    return if owner_steam_ids.include?(result.steam_id)

    perform_async(result.id)
    RingBellForResultWorker.perform_async(result.id)
  rescue StandardError => error
    Rails.logger.warn("New result push not queued: #{error.class}: #{error.message}")
  end
end
