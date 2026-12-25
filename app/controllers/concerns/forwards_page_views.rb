# Counts each page this app serves on jane.berlin's visits list (its ForwardedPageViewsController), from the
# server, after the page has gone out. It replaced a browser script that called jane.berlin, which ad blockers
# stopped, so the daily report missed many real visitors.
#
# Only successful GETs that answered with a whole HTML page count: not redirects, 404s, POSTs or JSON, not a
# Turbo frame, and not a link Turbo or the browser only fetched ahead because the pointer rested on it.
# The sending happens in ForwardPageViewWorker, so a page never waits for it or fails because of it.
module ForwardsPageViews
  extend ActiveSupport::Concern

  included do
    after_action :forward_page_view
  end

  private

  def forward_page_view
    return unless JaneBerlinBell.configured?
    return unless request.get? && response.successful? && response.media_type == "text/html"
    return if request.headers["Turbo-Frame"].present? || prefetch?

    ForwardPageViewWorker.perform_async(
      "subdomain" => page_view_site, "path" => request.path, "referrer" => request.referer,
      "ip" => visitor_ip, "user_agent" => request.user_agent, "country" => request.headers["CloudFront-Viewer-Country"],
      "fetch_metadata" => request.headers["Sec-Fetch-Site"].present?, "own" => own_page_view?
    )
  rescue StandardError => error
    Rails.logger.warn("Page view not forwarded: #{error.class}: #{error.message}")
  end

  # Turbo sends X-Sec-Purpose, browsers Sec-Purpose (or the older Purpose).
  def prefetch?
    [ "X-Sec-Purpose", "Sec-Purpose", "Purpose" ].any? { request.headers[_1].to_s.include?("prefetch") }
  end

  # The real visitor, as CloudFront saw them (the address isn't stored on either side, only hashed for the day).
  def visitor_ip
    viewer_address = request.headers["CloudFront-Viewer-Address"]
    return request.remote_ip if viewer_address.blank?

    viewer_address.delete_prefix("[").sub(/\]?:\d+\z/, "")
  end

  # Which row of the report the view belongs to: the game, or "pdxscore" for the main page.
  def page_view_site = raise NotImplementedError

  # Me, signed in through Steam: kept out of the counts, as on jane.berlin.
  def own_page_view? = false
end
