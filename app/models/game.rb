# A fixed, rarely-changing set of supported Paradox games -- a plain
# constant rather than a DB table, same pattern as Achievement::RARITY_TIERS/
# ScoreTier::ALL/Achievement::DIFFICULTY_POINTS.
class Game
  # A game with a favicon uses its own badge (app/assets/images/favicons/<name>.svg, the tech
  # library's icon copied from that site's repo) as its tab icon; the others keep the shared /icon.svg.
  # A game with tech_url/tech_name has a "tech library" (a reference site read from the
  # game files, for players chasing achievements); its sites show a cog button to it.
  # A game lives on <slug>.jane.berlin unless it has a host of its own. Its old_hosts still
  # reach it, and in production they forward to the host (see ApplicationController).
  # Whose latest result every game's front page shows first as an example of what you get (Jane's Steam account),
  # before two of the top scorers. See HomeController#sample_results.
  SAMPLE_STEAM_ID = "76561199079570785"

  ALL = [
    { slug: "vic3", steam_app_id: 529_340, name: "Victoria 3",
      wiki_achievements_url: "https://vic3.paradoxwikis.com/Achievements",
      tech_name: "Vic3 Tech Tree", tech_url: "https://victoria3.net/", favicon: "vic3",
      host: "scores.victoria3.net", old_hosts: %w[vic3.jane.berlin score.victoria3.net] },
    { slug: "hoi4", steam_app_id: 394_360, name: "Hearts of Iron IV",
      wiki_achievements_url: "https://hoi4.paradoxwikis.com/Achievements", favicon: "hoi4" },
    { slug: "ck3", steam_app_id: 1_158_310, name: "Crusader Kings III",
      wiki_achievements_url: "https://ck3.paradoxwikis.com/Achievements",
      tech_name: "CK3 tech", tech_url: "https://ck3tech.jane.berlin/", favicon: "ck3" },
    { slug: "ck2", steam_app_id: 203_770, name: "Crusader Kings II",
      wiki_achievements_url: "https://ck2.paradoxwikis.com/Achievements" },
    { slug: "eu5", steam_app_id: 3_450_310, name: "Europa Universalis V",
      wiki_achievements_url: "https://eu5.paradoxwikis.com/Achievements",
      tech_name: "EU5 Tech Tree", tech_url: "https://eu5tech.jane.berlin/", favicon: "eu5" },
    { slug: "eu4", steam_app_id: 236_850, name: "Europa Universalis IV",
      wiki_achievements_url: "https://eu4.paradoxwikis.com/Achievements",
      short_name: "EU4",
      tech_name: "EU4 tech", tech_url: "https://eu4tech.jane.berlin/", favicon: "eu4" }
  ].freeze

  # Games with a real subdomain/cert/CloudFront alias provisioned.
  # "eu4" joined this list once the real eu4.jane.berlin cutover completed
  # (it's the same app now, no longer a separate standalone sibling).
  LIVE_SLUGS = %w[vic3 hoi4 ck3 eu5 eu4 ck2].freeze

  def self.find_by_subdomain(slug)
    ALL.find { |game| game[:slug] == slug }
  end

  # The game whose own address, or one of its old ones, this is.
  def self.find_by_host(host)
    ALL.find { |game| game[:host] == host || game[:old_hosts]&.include?(host) }
  end

  def self.host(game)
    game[:host] || "#{game[:slug]}.jane.berlin"
  end

  def self.url(game)
    "https://#{host(game)}"
  end

  def self.find_by_slug!(slug)
    find_by_subdomain(slug) or raise ArgumentError, "Unknown game: #{slug.inspect}"
  end

  def self.live
    ALL.select { |game| LIVE_SLUGS.include?(game[:slug]) }
  end
end
