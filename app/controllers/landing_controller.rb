# pdxscore.com itself: a plain page with a big button for each featured game (Game::FEATURED_SLUGS), and the
# others in a quiet line below. No game of its own, so none of the per-game setup runs here.
class LandingController < ActionController::Base
  include ForwardsPageViews
  allow_browser versions: :modern
  layout false

  before_action :redirect_www

  def show
    @featured = Game::FEATURED_SLUGS.map { |slug| Game.find_by_slug!(slug) }
    @also = Game::ALSO_SLUGS.map { |slug, short| [ Game.find_by_slug!(slug), short ] }
    @sample_results = SampleResults.for_landing
  end

  def robots
    render plain: "User-agent: *\nAllow: /\n\nSitemap: https://#{Game::DOMAIN}/sitemap.xml\n"
  end

  def sitemap
    render xml: <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        <url><loc>https://#{Game::DOMAIN}/</loc></url>
      </urlset>
    XML
  end

  private

  def page_view_site = "pdxscore"

  # www.pdxscore.com forwards to pdxscore.com, in production (tests and development use other hosts).
  def redirect_www
    return unless Rails.env.production? && request.host != Game::DOMAIN

    redirect_to "https://#{Game::DOMAIN}#{request.fullpath}", allow_other_host: true, status: :moved_permanently
  end
end
