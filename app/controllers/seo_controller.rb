# robots.txt and sitemap.xml, per game. Every game lives on its own subdomain (eu5.jane.berlin, vic3.jane.berlin ...),
# and a sitemap may only list addresses of the host it is served from, so one shared static file (which listed only
# eu4's front page) was useless on the other five. Each host now gets its own: the front page, the leaderboard and
# every achievement of that game. News posts are left out: they are the same on every subdomain, and each says so with
# a canonical address on achievements.jane.berlin. Results and profiles are people's own pages and are marked noindex.
class SeoController < ApplicationController
  def robots
    expires_in 1.hour, public: true
    render plain: <<~TXT
      User-agent: *
      Allow: /
      # Signed-in pages and the Steam sign-in redirect: nothing for a crawler to index.
      Disallow: /steam/
      Disallow: /cockpit
      Disallow: /report-bug

      Sitemap: #{site_url}/sitemap.xml
    TXT
  end

  def sitemap
    expires_in 1.hour, public: true
    achievements = Achievement.where(game: current_game[:slug]).order(:id).select(:id, :updated_at)
    @entries = [ [ "#{site_url}/", achievements.maximum(:updated_at), "1.0" ], [ "#{site_url}/leaderboard", nil, "0.5" ] ]
    @entries += achievements.map { |a| [ achievement_url(a, host: site_host, protocol: "https"), a.updated_at, "0.7" ] }
    render formats: :xml
  end

  private

  def site_host = "#{current_game[:slug]}.jane.berlin"
  def site_url = "https://#{site_host}"
end
