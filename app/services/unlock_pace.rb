# Unlocks per week (or month) for one player, set against everybody else who plays
# the same game here: the median and the 90th percentile among players who unlocked
# at least one achievement in that period. Counting only the active ones is on
# purpose; most registered players unlock nothing in any given week, so a median
# over all of them would just be a flat zero.
#
# Others are only ever shown as these two numbers per period, never by name.
class UnlockPace
  PERIODS = { "week" => 26, "month" => 12 }.freeze
  CACHE_EXPIRY = 10.minutes

  Point = Struct.new(:starts_on, :you, :median, :top, :active_players)

  def self.for(user, per: "week")
    new(user, per).points
  end

  def initialize(user, per)
    @user = user
    @per = PERIODS.key?(per) ? per : "week"
  end

  attr_reader :per

  def points
    mine = your_counts
    others = Rails.cache.fetch("unlock_pace/#{@user.game}/#{per}/#{first_period.to_date}", expires_in: CACHE_EXPIRY) { other_stats }
    period_starts.map do |date|
      median, top, active = others[date] || [ 0, 0, 0 ]
      Point.new(date, mine[date] || 0, median, top, active)
    end
  end

  def period_starts
    @period_starts ||= begin
      dates = [ first_period.to_date ]
      dates << next_period(dates.last) while next_period(dates.last) <= current_period.to_date
      dates
    end
  end

  private

  def current_period
    now = Time.current.utc
    per == "month" ? now.beginning_of_month : now.beginning_of_week
  end

  def first_period
    count = PERIODS.fetch(per) - 1
    per == "month" ? current_period - count.months : current_period - count.weeks
  end

  def next_period(date)
    per == "month" ? date.next_month : date + 7
  end

  # date_trunc's argument is one of two literals, never user input.
  def trunc
    per == "month" ? "month" : "week"
  end

  def your_counts
    @user.user_achievements
         .where("unlocked_at >= ?", first_period)
         .group(Arel.sql("date_trunc('#{trunc}', unlocked_at)"))
         .count
         .transform_keys { |time| time.to_date }
  end

  # { period start date => [median, top 10%, active players] }
  def other_stats
    sql = <<~SQL.squish
      SELECT period, percentile_cont(0.5) WITHIN GROUP (ORDER BY unlocks) AS median,
             percentile_cont(0.9) WITHIN GROUP (ORDER BY unlocks) AS top, COUNT(*) AS active
      FROM (
        SELECT ua.user_id, date_trunc($3, ua.unlocked_at) AS period, COUNT(*) AS unlocks
        FROM user_achievements ua JOIN users u ON u.id = ua.user_id
        WHERE u.game = $1 AND ua.unlocked_at >= $2
        GROUP BY ua.user_id, period
      ) per_player
      GROUP BY period
    SQL
    rows = ActiveRecord::Base.connection.exec_query(sql, "UnlockPace", [ @user.game, first_period, trunc ])
    rows.to_h { |row| [ row["period"].to_date, [ row["median"].to_f.round(1), row["top"].to_f.round(1), row["active"].to_i ] ] }
  end
end
