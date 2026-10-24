# Turns the country names in an achievement's description into links to that country in the game's
# tech library (EU4: https://eu4tech.jane.berlin/#FRA/overview, Vic3: https://vic3tech.jane.berlin/#FRA, EU5: https://eu5tech.jane.berlin/#FRA).
# The names and tags come from the library's own links.json, fetched when first needed and kept for a
# few hours; if it can't be reached the text is simply shown without links. The file may also say how
# a link is written (`route`, and `dated_route` for libraries with several starts); without that it
# is EU4's shape.
#
# The date matters where a library has several starts: the page opens at the earliest start where the
# country exists, so "Start as USA in 1776" lands on the USA of 1776, not an empty 1444.
class CountryLinks
  TTL = 6.hours
  RETRY_AFTER = 5.minutes
  TIMEOUT = 2

  # Phrases that contain a country's name but aren't about it.
  PROTECTED = [ "Hong Kong" ].freeze

  # Mentions that are places, not countries (a trade node, a province, a region), by the
  # achievement's steam_api_name and then the name as written. Found by reading all 374 EU4 texts.
  NOT_COUNTRIES = {
    "achievement_all_your_trade_are_belong_to_us" => %w[Genoa Venice],
    "achievement_fezzan_corridors" => %w[Tunis Katsina Timbuktu],
    "achievement_pirate_bay_of_janjira" => %w[Gujarat],
    "achievement_lessons_of_hemmingstedt" => %w[Holland],
    "achievement_imperio_espanol" => %w[Cuzco],
    "achievement_rise_of_the_white_sheep" => %w[Tabriz],
    "achievement_nobody_wants_to_die" => %w[Timbuktu],
    "achievement_sons_of_carthage" => %w[Sicily Algiers Spain],
    "achievement_never_say_never" => %w[France],
    "achievement_animal_kingdom" => %w[Bengal],
    "achievement_the_ostenders" => %w[Bengal],
    "achievement_baltic_crusader" => %w[Russia],
    "achievement_new_new_deli" => %w[Delhi],
    "achievement_sun_never_sets_on_the_indian_empire" => %w[Ottawa],
    # Vic3 (read from its 141 texts)
    "go_west_young_man" => %w[Oregon],                       # a state
    "manifest_mexico" => %w[Texas],                          # a state
    "peccavi" => %w[Punjab],                                 # a state
    "grander_colombia" => %w[Colombia],                      # the name of a formable and a strategic region
    "achievement_sorbia_is_serbia" => %w[Saxony],            # a state
    # EU5 (read from its 75 texts)
    "saladin_legacy" => %w[Egypt Yemen],                     # an area and a region
    "there_can_be_only_one" => %w[Aachen]                    # a location
  }.freeze

  # Phrases where a country's name is part of something else (a journal entry title, a state), by
  # achievement: the name inside is left alone, anywhere else in the text it still links.
  NOT_COUNTRY_PHRASES = {
    "achievement_prussia_of_the_balkans" => [ "Prussia of the Balkans" ],
    "achievement_three_mountains" => [ "Ryukyu Islands" ]
  }.freeze

  Links = Struct.new(:base_url, :default_date, :route, :dated_route, :names, :regexp, keyword_init: true)

  class << self
    # text: a plain string; returns it as safe HTML with country names linked. Anything but a game
    # with a tech library (or text with no country in it) comes back escaped and unchanged.
    def linkify(text, game:, exclude: [], protect: [])
      text = text.to_s
      links = links_for(game)
      return ERB::Util.html_escape(text) unless links

      shielded = (PROTECTED + protect).flat_map { |phrase| text.enum_for(:scan, Regexp.new(Regexp.escape(phrase))).map { Regexp.last_match.begin(0)...Regexp.last_match.end(0) } }
      pieces = []
      cursor = 0
      text.enum_for(:scan, links.regexp).map { Regexp.last_match }.each do |m|
        name = m[0]
        next if exclude.include?(name) || shielded.any? { |range| range.cover?(m.begin(0)) }

        tag, date = links.names[name]
        pieces << ERB::Util.html_escape(text[cursor...m.begin(0)])
        pieces << anchor(name, url_for(links, tag, date))
        cursor = m.end(0)
      end
      pieces << ERB::Util.html_escape(text[cursor..])
      ActiveSupport::SafeBuffer.new(pieces.join)
    end

    def exclusions_for(achievement) = NOT_COUNTRIES.fetch(achievement&.steam_api_name.to_s, [])
    def protected_phrases_for(achievement) = NOT_COUNTRY_PHRASES.fetch(achievement&.steam_api_name.to_s, [])

    # For tests and after the library's data changes.
    def reset! = (@cache = {})

    private

    def anchor(name, url)
      ActionController::Base.helpers.link_to(name, url, target: "_blank", rel: "noopener",
        title: "Open #{name} in the tech library",
        class: "underline decoration-dotted underline-offset-2 hover:text-neutral-200")
    end

    def url_for(links, tag, date)
      path = date && date != links.default_date && links.dated_route ? format(links.dated_route, tag, date) : format(links.route, tag)
      "#{links.base_url}#{path}"
    end

    def links_for(game)
      base = Game::ALL.find { |g| g[:slug] == game }&.dig(:tech_url) or return nil
      @cache ||= {}
      entry = @cache[game]
      return entry[:links] if entry && Time.current < entry[:until]

      links = fetch(base)
      @cache[game] = { links: links, until: Time.current + (links ? TTL : RETRY_AFTER) }
      links
    end

    # The library's links.json as a Hash, or nil. Tests replace the source (config.x.country_links_source)
    # so none of them reaches the network.
    def fetch(base)
      # config.x hands back an empty options object for a key nobody set (and that object claims to
      # respond to everything), so only a real Proc counts as a configured source.
      custom = Rails.configuration.x.country_links_source
      source = custom.is_a?(Proc) ? custom : method(:download)
      data = source.call(base)
      names = data.is_a?(Hash) ? data["names"] : nil
      return nil unless names.is_a?(Hash) && names.any?

      word = "\\p{L}\\p{N}"
      regexp = Regexp.new("(?<![#{word}])(?:#{names.keys.sort_by { |n| -n.size }.map { |n| Regexp.escape(n) }.join("|")})(?![#{word}])")
      Links.new(base_url: base, default_date: data["default_date"], names: names, regexp: regexp,
                route: data["route"] || "#%s/overview", dated_route: data["dated_route"] || (data["route"] ? nil : "#%s/overview/%s"))
    rescue StandardError => e
      Rails.logger.warn("CountryLinks: couldn't read #{base}links.json: #{e.class}: #{e.message}")
      nil
    end

    def download(base)
      body = Net::HTTP.start(URI(base).host, 443, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        response = http.get("/links.json")
        response.is_a?(Net::HTTPSuccess) ? response.body : nil
      end
      body && JSON.parse(body)
    end
  end
end
