# The players whose achievements are most like a result's player: "your Paradox soulmates" on the
# year in review page (YearReviewsController). Compared against every other player's latest current
# result in the same game, so only people who calculated here can show up.
#
# Similarity is a weighted overlap of the two unlock sets (shared weight / weight of either), where an
# achievement weighs -ln(share of Steam players who have it): sharing a 0.3% one says far more than
# sharing "Win a war". Players with all or nearly all achievements share everything with each other,
# so among them it's the order they unlocked things in instead (rank correlation over their unlock
# order, "the same journey"), plus the longest run of achievements they did in exactly the same order.
class Soulmates
  Match = Data.define(:result, :percent, :shared_count, :rare_shared, :journey, :longest_chain)

  MIN_UNLOCKS = 5
  ALL_STARS_SHARE = 0.95
  # Jane plays every game but only wants to show up on these (see Game::NEVER_FEATURED).
  OWNER_GAMES = %w[eu4 vic3].freeze

  def self.for(result, limit: 3)
    new(result).top(limit)
  end

  def initialize(result)
    @result = result
  end

  def top(limit)
    @limit = limit
    return [] if mine.size < MIN_UNLOCKS

    matches = all_star?(mine) ? journey_matches : overlap_matches
    matches = overlap_matches if matches.empty?
    matches.first(limit)
  end

  private

  attr_reader :result

  def game = result.game

  # Achievement steam_api_name => weight; an achievement nobody has yet counts as very rare.
  def weights
    @weights ||= Achievement.where(game: game).pluck(:steam_api_name, :global_percent)
                            .to_h { |name, percent| [ name, -Math.log((percent.to_f / 100).clamp(0.0005, 1.0)) ] }
  end

  def total = weights.size

  def mine
    @mine ||= in_unlock_order(result.unlocked_snapshot.map { |entry| entry["steam_api_name"] },
                              result.unlocked_snapshot.map { |entry| entry["unlocked_at"]&.to_s })
  end

  # Names oldest unlock first, unknown dates last; only achievements the game still has.
  def in_unlock_order(names, dates) = self.class.oldest_first(names, dates) & weights.keys

  def all_star?(names) = names.size >= total * ALL_STARS_SHARE

  # [id, unlock names oldest first] of everyone else's latest current result in this game.
  def others
    @others ||= self.class.players(game).filter_map do |id, steam_id, names|
      [ id, names & weights.keys ] unless excluded_steam_ids.include?(steam_id)
    end
  end

  # [id, steam_id, unlock names oldest first] of every player's latest current result in a game. The
  # slow part of finding soulmates (every snapshot read and sorted), and the same for every page of that
  # game, so it's kept for a few minutes: a newly calculated player shows up as a soulmate soon after.
  def self.players(game)
    Rails.cache.fetch([ "soulmates/players", game ], expires_in: 10.minutes) do
      latest = Result.current_scoring.where(game: game).select("DISTINCT ON (steam_id) id").order(:steam_id, created_at: :desc)
      Result.where(id: latest).where(unlocked_count: MIN_UNLOCKS..)
            .pluck(:id, :steam_id, Arel.sql("jsonb_path_query_array(unlocked_snapshot, '$[*].steam_api_name')"),
                   Arel.sql("jsonb_path_query_array(unlocked_snapshot, '$[*].unlocked_at')"))
            .map { |id, steam_id, names, dates| [ id, steam_id, oldest_first(parse(names), parse(dates)) ] }
    end
  end

  def self.parse(names) = names.is_a?(String) ? JSON.parse(names) : names

  # Names oldest unlock first, unknown dates last.
  def self.oldest_first(names, dates)
    names.zip(dates).sort_by.with_index { |(_, date), index| [ date ? 0 : 1, date.to_s, index ] }.map(&:first)
  end

  def excluded_steam_ids
    [ result.steam_id ] + (OWNER_GAMES.include?(game) ? [] : Game::NEVER_FEATURED)
  end

  def overlap_matches
    my_set = mine.to_set
    my_weight = weight_of(mine)
    scored = others.filter_map do |id, names|
      shared = names.select { |name| my_set.include?(name) }
      next if shared.empty?

      shared_weight = weight_of(shared)
      [ id, shared_weight / (my_weight + weight_of(names) - shared_weight), shared ]
    end
    build(scored.max_by(@limit) { |_, score, _| score }) { |_, _, shared| { shared: shared } }
  end

  def journey_matches
    scored = others.select { |_, names| all_star?(names) }
                   .map { |id, names| [ id, rank_correlation(mine, names), names ] }
    build(scored.max_by(@limit) { |_, score, _| score }) do |_, _, names|
      { shared: names & mine, journey: true, longest_chain: longest_chain(mine, names) }
    end
  end

  def build(scored)
    results = Result.where(id: scored.map(&:first)).index_by(&:id)
    scored.filter_map do |id, score, *rest|
      details = yield(id, score, *rest)
      shared = details[:shared]
      Match.new(result: results.fetch(id), percent: (score * 100).round, shared_count: shared.size,
                rare_shared: rarest(shared), journey: details.fetch(:journey, false),
                longest_chain: details[:longest_chain])
    end
  end

  # The 3 rarest shared achievements worth showing off (Achievement.showy_tier?), as Achievement records for
  # their names and icons. Rare but easy ones only fill up when there aren't 3 others.
  def rarest(names)
    tiers = Achievement.where(game: game, steam_api_name: names).pluck(:steam_api_name, :difficulty_tier).to_h
    showy, easy = names.partition { |name| Achievement.showy_tier?(tiers[name]) }
    picked = (showy.max_by(3) { |name| weights[name] } + easy.max_by(3) { |name| weights[name] }).first(3)
    Achievement.where(game: game, steam_api_name: picked).sort_by { |achievement| picked.index(achievement.steam_api_name) }
  end

  def weight_of(names) = names.sum { |name| weights[name] }

  # Spearman's rank correlation of the order both did their common achievements in.
  def rank_correlation(a, b)
    in_b = b.each_with_index.to_h
    common = a.select { |name| in_b.key?(name) }
    n = common.size
    return 0.0 if n < 2

    b_rank = common.sort_by { |name| in_b[name] }.each_with_index.to_h
    1 - 6.0 * common.each_with_index.sum { |name, rank| (rank - b_rank[name])**2 } / (n * (n**2 - 1))
  end

  # The longest run of achievements both unlocked one after another in the same order.
  def longest_chain(a, b)
    best = 0
    previous = Array.new(b.size + 1, 0)
    a.each do |name|
      current = Array.new(b.size + 1, 0)
      b.each_with_index do |other, j|
        next unless name == other

        current[j + 1] = previous[j] + 1
        best = current[j + 1] if current[j + 1] > best
      end
      previous = current
    end
    best
  end
end
