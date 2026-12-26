# Puts a new calculation into the bell on jane.berlin: the player's name, the game,
# the score and a link to the result page (see JaneBerlinBell). Queued next to the
# phone push by NotifyNewResultWorker.enqueue_for, as its own job so either can
# fail and retry without the other. Does nothing when the bell isn't set up, or if
# the result has gone. source is "visit" when opening a year page refreshed the score
# (see NotifyNewResultWorker), so the bell can tell it apart from a calculation.
class RingBellForResultWorker
  include Sidekiq::Job

  sidekiq_options queue: :default, retry: 3

  def perform(result_id, source = "calculated")
    return unless JaneBerlinBell.configured?

    result = Result.find_by(id: result_id) or return
    game = Game.find_by_subdomain(result.game)

    JaneBerlinBell.ring(game: game ? game[:name] : result.game, player: result.display_name, score: result.score,
                        tier: result.tier_name, source:, result_url: "#{game ? Game.url(game) : "https://#{result.game}.#{Game::DOMAIN}"}/results/#{result.id}")
  end
end
