class Achievement < ApplicationRecord
  has_many :user_achievements, dependent: :destroy
  has_many :users, through: :user_achievements

  # Ordered rarest-last; global_percent is the % of players who've
  # unlocked it, so the lookup below picks the first threshold it beats.
  #
  # Recalibrated against EU4's real achievement distribution (checked
  # live: even the single most-common achievement is only unlocked by
  # 28.4% of players, median 1.6%) -- generic percent bands like "5% =
  # red, 40% = brown" made red alone catch 44% of all 373 achievements,
  # while brown caught none at all. These bands are front-loaded toward
  # red/violet instead so a genuinely rare (~1-2%) achievement reads as
  # violet, not lumped in with the ~44%-wide red band it used to fall into.
  # Shared across every game in this app -- a per-game recalibration can
  # happen later if a game's real distribution turns out meaningfully
  # different, but this is a reasonable starting point everywhere.
  RARITY_TIERS = [
    [ 1.5, "violet" ],
    [ 5, "red" ],
    [ 10, "green" ],
    [ 15, "yellow" ],
    [ 100, "brown" ]
  ].freeze

  def self.rarity_tier_for(global_percent)
    RARITY_TIERS.find { |threshold, _tier| global_percent <= threshold }&.last || RARITY_TIERS.last.last
  end

  # Difficulty, unlike rarity, isn't derivable from Steam's API -- it's
  # each Paradox wiki's own editor-assessed rating (see Game::ALL's
  # wiki_achievements_url per game), which players of the original EU4
  # version of this app pointed out is a much better signal for "is this
  # actually hard" than global unlock %: an obscure achievement can be
  # rare just because few people attempt that exact weird playthrough,
  # not because it's difficult. Ordered easiest-first; points double each
  # step, so the rarest/hardest tier is worth ~30x an easy one. Every
  # Paradox wiki checked so far (EU4, Vic3) uses this same six-tier
  # very_easy..insane scale, so it's shared across games rather than
  # per-game data.
  DIFFICULTY_POINTS = {
    "very_easy" => 5,
    "easy" => 10,
    "medium" => 19,
    "hard" => 39,
    "very_hard" => 77,
    "insane" => 155
  }.freeze

  DIFFICULTY_TIERS_ASCENDING = DIFFICULTY_POINTS.keys.freeze

  # Worth showing off as "rare": a very easy or easy achievement can still be rare just because few
  # bother (EU4's Imposter Syndrome, 0.8%, or Truly Good Maaaaa-tch), and impresses nobody. Unrated
  # ones count as showy, since nothing says they're easy.
  NOT_SHOWY_TIERS = %w[very_easy easy].freeze

  def self.showy_tier?(difficulty_tier) = !NOT_SHOWY_TIERS.include?(difficulty_tier)

  # The index (into DIFFICULTY_TIERS_ASCENDING) of the hardest tier this player has proven: the hardest tier
  # where they have at least PROVEN_COUNT unlocks at that tier or above, or -1 if none (a beginner). Not just their
  # single hardest unlock (until December 2026): one lucky very_hard made a mostly-medium player's window
  # hard/very_hard/insane, with nothing in reach. Shared by RecommendNextAchievements and
  # SuggestHarderAchievement so the two agree on what "the player's frontier" means. user.achievements is
  # already scoped to the player's game.
  PROVEN_COUNT = 3

  def self.furthest_tier_index_for(user)
    ascending = DIFFICULTY_TIERS_ASCENDING
    indexes = user.achievements.pluck(:difficulty_tier).filter_map { |tier| ascending.index(tier) }.sort.reverse
    indexes[PROVEN_COUNT - 1] || -1
  end

  # The hardest tier index this player has earned the right to see in
  # RecommendNextAchievements -- "at least one tier above their proven
  # frontier". A brand new player (furthest -1, nothing unlocked yet)
  # still gets ceiling 1 (very_easy+easy), not just very_easy -- keeps a
  # total-beginner recommendation from being a single flat tier.
  def self.tier_ceiling_for(user)
    ascending = DIFFICULTY_TIERS_ASCENDING
    [ [ furthest_tier_index_for(user) + 1, 1 ].max, ascending.size - 1 ].min
  end
end
