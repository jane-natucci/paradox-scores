# Passes one page view on to jane.berlin's visits list (see ForwardsPageViews). Only the view; a failure costs one
# count, so it's tried a couple of times and then dropped.
class ForwardPageViewWorker
  include Sidekiq::Job

  sidekiq_options queue: :default, retry: 2

  DEFAULT_URL = "https://jane.berlin/beacon/page_views".freeze

  def self.url = ENV["JANE_BERLIN_PAGE_VIEWS_URL"].presence || DEFAULT_URL

  def perform(view, http_post = nil)
    return unless JaneBerlinBell.configured?

    status = (http_post || JaneBerlinBell.method(:default_post)).call(self.class.url, view.merge("app" => "paradox-scores").to_json, JaneBerlinBell.token)
    raise JaneBerlinBell::Error, "jane.berlin answered HTTP #{status} to a page view" unless (200..299).cover?(status)
  end
end
