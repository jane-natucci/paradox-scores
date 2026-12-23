# A fixed, rarely-changing set of supported Paradox games -- a plain
# constant rather than a DB table, same pattern as Achievement::RARITY_TIERS/
# ScoreTier::ALL/Achievement::DIFFICULTY_POINTS.
class Game
  # A game with a favicon uses its own badge (app/assets/images/favicons/<name>.svg, the tech
  # library's icon copied from that site's repo) as its tab icon; the others keep the shared /icon.svg (a trophy badge, also pdxscore.com's icon).
  # steam_icon: the game's own icon on Steam (the hash Steam's ICommunityService/GetApps gives), shown on the main page.
  # A game with tech_url/tech_name has a "tech library" (a reference site read from the
  # game files, for players chasing achievements); its sites show a cog button to it.
  # Every game lives on <slug>.pdxscore.com (since December 2026). Its old addresses, <slug>.jane.berlin and
  # any old_hosts, still reach it, and in production they forward there (see ApplicationController).
  # pdxscore.com itself is the main page, with buttons to the games (LandingController).
  # The players whose latest results the front pages show as examples of what you get, picked by hand in
  # December 2026: anime avatars and good scores. A game with none here shows its top scorers (SampleResults).
  FEATURED_PLAYERS = {
    "eu4" => %w[76561198128832590 76561198012897196 76561198271403274], # Nagato Yuki, Renegateor, MrBossky
    "hoi4" => %w[76561198429024899 76561199014434538 76561199030134187], # Pigswig, Gradenexe, Camarao191
    "ck3" => %w[76561198040047533 76561198082997714] # JakeLouth, The One Eye in the Pyramid
  }.freeze
  # pdxscore.com's carousel, in this order: [game, Steam id].
  LANDING_FEATURED = [
    [ "eu4", "76561198128832590" ], [ "hoi4", "76561198429024899" ], [ "ck3", "76561198040047533" ],
    [ "eu4", "76561198012897196" ], [ "hoi4", "76561199014434538" ], [ "ck3", "76561198082997714" ]
  ].freeze
  # Never shown as an example, not even among the top scorers: Jane's own Steam account.
  NEVER_FEATURED = %w[76561199079570785].freeze

  DOMAIN = "pdxscore.com"
  # The main page's addresses. pdxscore.localhost is for trying it in development.
  LANDING_HOSTS = [ DOMAIN, "www.#{DOMAIN}", "pdxscore.localhost" ].freeze
  # The games the main page offers as big buttons, in this order. Then a short line for ALSO_SLUGS, by their
  # short names, so the carousel below still shows on a laptop screen.
  FEATURED_SLUGS = %w[vic3 eu4 hoi4].freeze
  ALSO_SLUGS = { "ck3" => "CK3", "eu5" => "EU5", "stellaris" => "Stellaris" }.freeze

  ALL = [
    { slug: "vic3", steam_app_id: 529_340, name: "Victoria 3",
      wiki_achievements_url: "https://vic3.paradoxwikis.com/Achievements",
      tech_name: "Vic3 Tech Tree", tech_url: "https://victoria3.net/", favicon: "vic3", steam_icon: "da7eddaef804905207eaf0ba9580b5026385f041",
      old_hosts: %w[scores.victoria3.net score.victoria3.net] },
    { slug: "hoi4", steam_app_id: 394_360, name: "Hearts of Iron IV",
      wiki_achievements_url: "https://hoi4.paradoxwikis.com/Achievements", favicon: "hoi4",
      steam_icon: "67b15e2336311b4b4f1eb5c802af0c0dbe644195" },
    { slug: "ck3", steam_app_id: 1_158_310, name: "Crusader Kings III",
      wiki_achievements_url: "https://ck3.paradoxwikis.com/Achievements",
      tech_name: "CK3 tech", tech_url: "https://ck3tech.jane.berlin/", favicon: "ck3",
      steam_icon: "8a0d88dfaff790ea1aa2b9fcf50d4e3b4f49cf56" },
    { slug: "ck2", steam_app_id: 203_770, name: "Crusader Kings II",
      wiki_achievements_url: "https://ck2.paradoxwikis.com/Achievements" },
    { slug: "eu5", steam_app_id: 3_450_310, name: "Europa Universalis V",
      wiki_achievements_url: "https://eu5.paradoxwikis.com/Achievements",
      tech_name: "EU5 Tech Tree", tech_url: "https://eu5tech.jane.berlin/", favicon: "eu5" },
    { slug: "eu4", steam_app_id: 236_850, name: "Europa Universalis IV",
      wiki_achievements_url: "https://eu4.paradoxwikis.com/Achievements",
      short_name: "EU4",
      tech_name: "EU4 tech", tech_url: "https://eu4tech.jane.berlin/", favicon: "eu4",
      steam_icon: "2553e828486183a4f5d5eb33036a95f07c698ded" },
    { slug: "stellaris", steam_app_id: 281_990, name: "Stellaris",
      wiki_achievements_url: "https://stellaris.paradoxwikis.com/Achievements" }
  ].freeze

  # Games with a real subdomain/cert/CloudFront alias provisioned.
  # "eu4" joined this list once the real eu4.jane.berlin cutover completed
  # (it's the same app now, no longer a separate standalone sibling).
  LIVE_SLUGS = %w[vic3 hoi4 ck3 eu5 eu4 ck2 stellaris].freeze

  def self.find_by_subdomain(slug)
    ALL.find { |game| game[:slug] == slug }
  end

  # The game whose own address, or one of its old ones, this is.
  def self.find_by_host(host)
    ALL.find { |game| host(game) == host || old_hosts(game).include?(host) }
  end

  def self.host(game)
    "#{game[:slug]}.#{DOMAIN}"
  end

  def self.old_hosts(game)
    [ "#{game[:slug]}.jane.berlin", *game[:old_hosts] ]
  end

  def self.steam_icon_url(game)
    "https://shared.akamai.steamstatic.com/community_assets/images/apps/#{game[:steam_app_id]}/#{game[:steam_icon]}.jpg"
  end

  def self.landing_host?(host)
    LANDING_HOSTS.include?(host)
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
