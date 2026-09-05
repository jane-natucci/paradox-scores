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
end
