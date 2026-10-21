# Tells my phone (through ntfy) that somebody new signed in through Steam. Generic
# text only, the game's name at most -- see Ntfy for why. Does nothing when ntfy isn't
# set up.
class NotifyNewSignInWorker
  include Sidekiq::Job

  sidekiq_options queue: :default, retry: 3

  def perform(game_slug)
    return unless Ntfy.configured?

    game = Game.find_by_subdomain(game_slug)
    Ntfy.publish(title: "🔑 New sign-in", message: "Someone signed in through Steam on #{game ? game[:short_name] || game[:name] : "the site"}")
  end

  # Called from the sign-in itself: a failed notification must never fail the sign-in.
  def self.enqueue(game_slug)
    perform_async(game_slug)
  rescue StandardError => error
    Rails.logger.warn("New sign-in push not queued: #{error.class}: #{error.message}")
  end
end
