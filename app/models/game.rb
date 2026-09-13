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
    # Tested at eu4upgrade.jane.berlin via SUBDOMAIN_ALIASES below, not yet
    # live at eu4.jane.berlin -- that's the separate, standalone app below
    # (see EU4_SIBLING) until the real cutover happens. Do not merge the two.
    { slug: "eu4", steam_app_id: 236_850, name: "Europa Universalis IV",
      wiki_achievements_url: "https://eu4.paradoxwikis.com/Achievements",
      short_name: "EU4" }
  ].freeze

  # Games with a real subdomain/cert/CloudFront alias provisioned -- ck2 is
  # registered above (inert config) but not live yet, so it's left out of
  # any "also available for" cross-linking until its own infra/data exists.
  # "eu4" is deliberately excluded too: it's only live at the throwaway
  # eu4upgrade.jane.berlin test subdomain so far, not validated for the
  # cross-linking footer yet.
  LIVE_SLUGS = %w[vic3 hoi4 ck3 eu5].freeze

  # EU4's real, actively-trafficked app lives in its own separate repo/
  # process rather than as this Game::ALL "eu4" entry -- included in the
  # cross-linking footer (see the layout) as its own standalone sibling,
  # not part of the ALL/live distinction above. Must not be confused with
  # the Game::ALL "eu4" entry above, which is the in-progress paradox-scores
  # port tested at eu4upgrade.jane.berlin.
  EU4_SIBLING = { slug: "eu4", name: "Europa Universalis IV" }.freeze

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
