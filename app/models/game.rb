# A fixed, rarely-changing set of supported Paradox games -- a plain
# constant rather than a DB table, same pattern as Achievement::RARITY_TIERS/
# ScoreTier::ALL/Achievement::DIFFICULTY_POINTS. Only "vic3" has real
# infra/DNS pointed at it initially; the others are inert config until
# their own subdomain/cert/data are set up (see the umbrella-app plan).
class Game
  ALL = [
    { slug: "vic3", steam_app_id: 529_340, name: "Victoria 3",
      wiki_achievements_url: "https://vic3.paradoxwikis.com/Achievements" },
    { slug: "hoi4", steam_app_id: 394_360, name: "Hearts of Iron IV",
      wiki_achievements_url: "https://hoi4.paradoxwikis.com/Achievements" },
    { slug: "ck3", steam_app_id: 1_158_310, name: "Crusader Kings III",
      wiki_achievements_url: "https://ck3.paradoxwikis.com/Achievements" },
    { slug: "ck2", steam_app_id: 203_770, name: "Crusader Kings II",
      wiki_achievements_url: "https://ck2.paradoxwikis.com/Achievements" },
    { slug: "eu5", steam_app_id: 3_450_310, name: "Europa Universalis V",
      wiki_achievements_url: "https://eu5.paradoxwikis.com/Achievements" },
    # Live at eu4.jane.berlin (real cutover complete) -- eu4upgrade.jane.berlin
    # (see SUBDOMAIN_ALIASES below) was the throwaway staging subdomain used
    # to validate this before the cutover; safe to retire once confirmed
    # stable for a while.
    { slug: "eu4", steam_app_id: 236_850, name: "Europa Universalis IV",
      wiki_achievements_url: "https://eu4.paradoxwikis.com/Achievements",
      short_name: "EU4" }
  ].freeze

  # Games with a real subdomain/cert/CloudFront alias provisioned -- ck2 is
  # registered above (inert config) but not live yet, so it's left out of
  # any "also available for" cross-linking until its own infra/data exists.
  # "eu4" joined this list once the real eu4.jane.berlin cutover completed
  # (it's the same app now, no longer a separate standalone sibling).
  LIVE_SLUGS = %w[vic3 hoi4 ck3 eu5 eu4].freeze

  # TEMPORARY, remove once eu4upgrade.jane.berlin is retired at real cutover:
  # lets the test subdomain resolve to the real "eu4" slug without that slug
  # ever being "eu4upgrade" in the DB or in rake task invocations.
  SUBDOMAIN_ALIASES = { "eu4upgrade" => "eu4" }.freeze

  def self.find_by_subdomain(slug)
    ALL.find { |game| game[:slug] == (SUBDOMAIN_ALIASES[slug] || slug) }
  end

  def self.find_by_slug!(slug)
    find_by_subdomain(slug) or raise ArgumentError, "Unknown game: #{slug.inspect}"
  end

  def self.live
    ALL.select { |game| LIVE_SLUGS.include?(game[:slug]) }
  end
end
