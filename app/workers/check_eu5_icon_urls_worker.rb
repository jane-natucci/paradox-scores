# Daily EU5 icon URL health check (see CheckEu5IconUrls), moved off
# cron + `docker exec` into the paradox-scores-sidekiq container.
class CheckEu5IconUrlsWorker
  include Sidekiq::Job

  sidekiq_options queue: :default

  def perform
    CheckEu5IconUrls.call
  end
end
