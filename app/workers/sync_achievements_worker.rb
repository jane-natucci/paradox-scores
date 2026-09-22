# Daily achievement schema + global rarity sync for every game (see
# SyncGameAchievements), moved off cron + `docker exec` into the
# paradox-scores-sidekiq container so all of paradox-scores' recurring
# work lives in one place. `bin/rails games:sync_achievements[slug]`
# still exists for one-off/manual runs against a single game.
class SyncAchievementsWorker
  include Sidekiq::Job

  sidekiq_options queue: :default

  def perform
    Game::ALL.each { |game| SyncGameAchievements.call(game) }
  end
end
