# "Your 2026 in EU4": what a result's player unlocked in one calendar year, read from the result's own
# unlock snapshot (so it shows what the result showed when it was calculated). Its page is
# /results/:id/:year (YearReviewsController), with the player's soulmates below (Soulmates).
class YearInReview
  # The year the result pages point to: the current one in December, last year's in January.
  # Outside that season the result page shows no link to it (the page itself still opens).
  def self.season_year(today = Date.current)
    return today.year if today.month == 12
    today.year - 1 if today.month == 1
  end

  # The page's closing wish for the next year, in each game's own terms.
  WISHES = {
    "hoi4" => "many more successful encirclements and naval landings",
    "vic3" => "many more profitable tooling workshops, high employment and laws that pass"
  }.freeze
  DEFAULT_WISH = "many more successful sieges and naval bombardments"

  attr_reader :result, :year

  def wish = WISHES.fetch(result.game, DEFAULT_WISH)

  def initialize(result, year)
    @result = result
    @year = year.to_i
  end

  # The year's unlocks, newest first (the snapshot's own order).
  def unlocks
    @unlocks ||= result.unlocked_achievements.select { |achievement| achievement.unlocked_at&.year == year }
  end

  def any? = unlocks.any?

  # The hardest by the wiki's difficulty, the rarer one when two are as hard.
  def hardest
    unlocks.max_by { |achievement| [ achievement.difficulty_points.to_i, -global_percent(achievement) ] }
  end

  # The one the fewest Steam players have (share in percent today), other than the hardest when there's
  # another, so the two cards don't show the same achievement. Rare but easy ones (Achievement.showy) only
  # when there's nothing else.
  def rarest
    others = unlocks.size > 1 ? unlocks - [ hardest ] : unlocks
    candidates = others.select { |achievement| Achievement.showy_tier?(achievement.difficulty_tier) }.presence || others
    candidates.min_by { |achievement| global_percent(achievement) }
  end

  # The score is the sum of the unlocks' difficulty points (SyncUserSteamAchievements), so the year's
  # growth is the points of the year's unlocks, as the snapshot counted them.
  def points_gained = unlocks.sum { |achievement| achievement.difficulty_points.to_i }

  def score_at_start
    result.unlocked_achievements.reject { |achievement| achievement.unlocked_at && achievement.unlocked_at.year >= year }
          .sum { |achievement| achievement.difficulty_points.to_i }
  end

  # [month number, points, unlocks] for every month of the year so far.
  def months
    last = year == Date.current.year ? Date.current.month : 12
    by_month = unlocks.group_by { |achievement| achievement.unlocked_at.month }
    (1..last).map do |month|
      in_month = by_month.fetch(month, [])
      [ month, in_month.sum { |achievement| achievement.difficulty_points.to_i }, in_month.size ]
    end
  end

  def global_percent(achievement)
    global_percents.fetch(achievement.steam_api_name, 100.0)
  end

  # [month name, number of unlocks] of the month with the most, the earlier month on a tie.
  def busiest_month
    counts = unlocks.group_by { |achievement| achievement.unlocked_at.month }.transform_values(&:size)
    month, count = counts.max_by { |month, count| [ count, -month ] }
    month && [ Date::MONTHNAMES[month], count ]
  end

  private

  def global_percents
    @global_percents ||= Achievement.where(game: result.game, steam_api_name: unlocks.map(&:steam_api_name))
                                    .pluck(:steam_api_name, :global_percent).to_h { |name, percent| [ name, percent.to_f ] }
  end
end
