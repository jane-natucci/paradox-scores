module ApplicationHelper
  # Colors used both for per-achievement rarity badges (only brown through
  # violet -- see Achievement::RARITY_TIERS) and for the overall score
  # tier below (all seven, gold being the score-only top tier).
  # The "yellow" key (labeled "Silver" -- see TIER_LABELS below) uses an
  # actual silver/slate color rather than yellow, now that it reads as a
  # tier name instead of a color name. Key stays "yellow" everywhere it's
  # data (CSS lookups, persisted tier_key on every Result) -- only the
  # color value changed, so nothing needed migrating.
  RARITY_TEXT_CLASSES = {
    "brown" => "text-amber-700",
    "yellow" => "text-slate-300",
    "green" => "text-emerald-400",
    "blue" => "text-sky-400",
    "red" => "text-red-500",
    "violet" => "text-violet-500",
    "gold" => "text-amber-300"
  }.freeze

  RARITY_GLOW_CLASSES = {
    "brown" => "shadow-amber-700/30",
    "yellow" => "shadow-slate-300/40",
    "green" => "shadow-emerald-400/40",
    "blue" => "shadow-sky-400/40",
    "red" => "shadow-red-500/40",
    "violet" => "shadow-violet-500/50",
    "gold" => "shadow-amber-300/50"
  }.freeze

  # Defense-in-depth for an icon_url that's present but dead -- despite
  # SyncGameAchievements rewriting Steam's icon URLs off their retired CDN
  # domain, Steam's own API occasionally returns an icon field with no
  # hash at all (a genuinely broken achievement, not a domain issue), and
  # a future CDN change would hit this same failure mode again. Same
  # pattern as the achievements app's own achievement_icon_onerror. Add
  # as the `onerror:` option on an `image_tag` call.
  # An achievement's text with the countries it names linked to the game's tech library.
  def linked_description(achievement)
    CountryLinks.linkify(achievement.description, game: achievement.game, exclude: CountryLinks.exclusions_for(achievement),
      protect: CountryLinks.protected_phrases_for(achievement))
  end

  def achievement_icon_onerror
    "this.onerror=null;this.src='#{image_path("achievement-placeholder.svg")}';"
  end

  def rarity_text_class(tier)
    RARITY_TEXT_CLASSES.fetch(tier, "text-neutral-300")
  end

  def rarity_glow_class(tier)
    RARITY_GLOW_CLASSES.fetch(tier, "")
  end

  # Display word for a score tier's color key -- distinct from the key
  # itself, which stays as-is everywhere else (CSS lookups above, and the
  # tier_key persisted on every Result, old and new alike) since this is
  # purely a copy change, not a data one. "Brown"/"yellow" read as plain
  # colors; "Bronze"/"Silver" read as tiers, matching gold at the top.
  TIER_LABELS = {
    "brown" => "Bronze",
    "yellow" => "Silver",
    "green" => "Green",
    "blue" => "Blue",
    "red" => "Red",
    "violet" => "Violet",
    "gold" => "Gold"
  }.freeze

  def tier_label(key)
    TIER_LABELS.fetch(key, key)
  end

  # Per-achievement badges now reflect wiki difficulty rather than Steam
  # rarity (see Achievement::DIFFICULTY_POINTS) -- reuses the same 5 rarity
  # colors plus "blue" (otherwise score-tier-only) for the 6th tier, easiest
  # to hardest, so the badge tells you how hard it actually is, not just
  # how few people happened to do it.
  DIFFICULTY_TEXT_CLASSES = {
    "very_easy" => RARITY_TEXT_CLASSES.fetch("brown"),
    "easy" => RARITY_TEXT_CLASSES.fetch("yellow"),
    "medium" => RARITY_TEXT_CLASSES.fetch("green"),
    "hard" => RARITY_TEXT_CLASSES.fetch("blue"),
    "very_hard" => RARITY_TEXT_CLASSES.fetch("red"),
    "insane" => RARITY_TEXT_CLASSES.fetch("violet")
  }.freeze

  def difficulty_text_class(tier)
    DIFFICULTY_TEXT_CLASSES.fetch(tier, "text-neutral-300")
  end

  # Result snapshots created before difficulty data existed only have
  # rarity_tier/points -- these fall back to that rather than a blank
  # badge, matching "old shared links keep showing what they showed when
  # generated" (see Result).
  def achievement_tier_label(item)
    item.difficulty_tier&.tr("_", " ") || item.rarity_tier
  end

  def achievement_tier_class(item)
    item.difficulty_tier ? difficulty_text_class(item.difficulty_tier) : rarity_text_class(item.rarity_tier)
  end

  def achievement_points(item)
    item.difficulty_points || item.points
  end

  # Each game's wiki difficulty table anchors each row with an id matching
  # the achievement's exact display name, spaces replaced by underscores
  # (e.g. "Basileus" -> #Basileus -- verified directly against the live
  # EU4 wiki page, other punctuation/unicode left as-is; same MediaWiki
  # convention applies across every Paradox wiki). nil for achievements
  # with no difficulty data (pre-migration Result snapshots, or a game
  # whose data hasn't been backfilled yet), since there's nothing to
  # point at.
  # "EU4" rather than "Europa Universalis IV" in titles/headings/badges --
  # matches eu4.jane.berlin's own long-established copy exactly (it has
  # real users/Reddit threads that already know it by that name). No other
  # game has a short_name, so this is a no-op for them.
  def brand_name
    current_game[:short_name] || current_game[:name]
  end

  # What the score is called on this game's site: "Strength Score" unless the
  # game names it otherwise (Victoria 3: "Achievement Score").
  def score_name
    current_game[:score_name] || "Strength Score"
  end

  # For running text: "a strength score", "an achievement score".
  def a_score_name
    name = score_name.downcase
    "#{name.match?(/\A[aeiou]/) ? "an" : "a"} #{name}"
  end

  # The site's own name, e.g. "EU4 Strength Score", "Victoria 3 Achievement Score".
  def site_name
    "#{brand_name} #{score_name}"
  end

  def wiki_difficulty_url(item)
    return unless item.difficulty_tier

    "#{current_game[:wiki_achievements_url]}##{item.name.tr(" ", "_")}"
  end

  ACHIEVEMENTS_APP_BASE_URL = "https://achievements.jane.berlin"

  # This app's own achievement page (#21), now the primary link target for
  # achievement icons/names wherever they're shown (recommendations, unlock
  # history, leaderboard, the achievement wall) -- achievements.jane.berlin
  # is no longer where a visitor lands from a click here.
  #
  # Accepts a real Achievement (has a live #id) or a plain-data stand-in
  # (Hash, or the OpenStructs Result's frozen JSONB snapshots deserialize
  # into for recommended/harder/unlocked achievements -- see Result) that
  # only carries :steam_api_name, no live id. Resolved via one
  # game-wide steam_api_name -> id lookup, memoized per request, rather
  # than a query per item -- a completionist's full unlock history can be
  # a couple hundred rows.
  def achievement_id_by_steam_api_name
    @achievement_id_by_steam_api_name ||= Achievement.where(game: current_game[:slug]).pluck(:steam_api_name, :id).to_h
  end

  def achievement_page_path(item)
    return achievement_path(item) if item.is_a?(Achievement)

    steam_api_name = item.is_a?(Hash) ? item[:steam_api_name] : item.steam_api_name
    id = achievement_id_by_steam_api_name[steam_api_name]
    achievement_path(id) if id
  end

  # Logs the visitor in there (by steam_id) and auto-creates a Chain out
  # of the recommended achievements (in order), landing on it directly --
  # same cross-app flow eu4.jane.berlin already offers, generalized on
  # the achievements-app side to take a steam_app_id (see its
  # SessionsController#game_from_params) instead of assuming EU4.
  def achievements_app_create_chain_url(achievements, description:)
    params = {
      steam_id: (current_user || verified_user)&.steam_id || verified_steam["id"],
      steam_app_id: current_game[:steam_app_id],
      achievements: achievements.map(&:steam_api_name),
      title: "My #{current_game[:name]} #{score_name} next steps",
      description: description
    }
    "#{ACHIEVEMENTS_APP_BASE_URL}/login/steam_id?#{params.to_query}"
  end

  # "1,234 h played", from Steam's minutes; nil when Steam didn't say (or it's zero).
  def playtime_label(minutes)
    return if minutes.blank? || minutes.zero?

    hours = (minutes / 60.0).round
    hours.zero? ? "under 1 h played" : "#{number_with_delimiter(hours)} h played"
  end

  # See ScoreTier for the tier data itself -- kept there (not here) so
  # SessionsController can also use it when snapshotting a Result.
  def score_tier(score)
    ScoreTier.for(score)[:key]
  end

  def score_tier_name(score)
    ScoreTier.for(score)[:name]
  end

  def score_tier_message(score)
    ScoreTier.for(score)[:message]
  end

  # The most this game's achievements can add up to. A tier above it can't be reached
  # by anybody here (HoI4 tops out at Master, CK3 at Expert), so it isn't listed.
  MAX_SCORE_CACHE_EXPIRY = 1.hour

  def max_score_for_game(slug)
    Rails.cache.fetch("max_score/#{slug}", expires_in: MAX_SCORE_CACHE_EXPIRY) do
      Achievement.where(game: slug).sum(:difficulty_points)
    end
  end

  # Native-title tooltip text listing the score range of every tier that can be reached
  # in this game, ascending. `score` keeps the viewer's own tier listed even if the game's
  # maximum has since dropped below it.
  def score_tier_tooltip(score = 0)
    ceiling = current_game ? max_score_for_game(current_game[:slug]) : 0
    ceiling = [ ceiling, score ].max
    tiers = ceiling.zero? ? ScoreTier::ALL : ScoreTier::ALL.select { |tier| tier[:min] <= ceiling }
    ascending = tiers.reverse
    ascending.each_with_index.map do |tier, index|
      next_tier = ascending[index + 1]
      range = next_tier ? "#{number_with_delimiter(tier[:min])}–#{number_with_delimiter(next_tier[:min] - 1)}" : "#{number_with_delimiter(tier[:min])}+"
      "#{tier[:name]} (#{tier_label(tier[:key])}): #{range}"
    end.join("\n")
  end
end
