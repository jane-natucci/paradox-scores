# Caps how many OpenAI recommendation calls can run per day, so a client
# repeatedly re-syncing (each genuine new unlock triggers one call) can't
# run up the OpenAI bill. Backed by Postgres rows (not Rails.cache) so the
# caps survive redeploys. Two layers, both enforced: a global daily total,
# and a per-IP daily total.
class RecommendationRateLimiter
  # About 16 times the busiest day so far (305 calls on 25 Dec 2026), so the worst case stays near $25 a day.
  GLOBAL_DAILY_LIMIT = Integer(ENV.fetch("RECOMMENDATIONS_GLOBAL_DAILY_LIMIT", 5_000))
  PER_IP_DAILY_LIMIT = Integer(ENV.fetch("RECOMMENDATIONS_PER_IP_DAILY_LIMIT", 20))

  class LimitReached < StandardError; end

  def self.consume!(ip_address)
    new(ip_address).consume!
  end

  def initialize(ip_address)
    @ip_address = ip_address
  end

  def consume!
    today = Date.current

    global_row = DailyRecommendationCount.find_or_create_by!(date: today) { |r| r.count = 0 }
    global_incremented = DailyRecommendationCount
      .where(id: global_row.id)
      .where("count < ?", GLOBAL_DAILY_LIMIT)
      .update_all("count = count + 1")
    raise LimitReached if global_incremented.zero?

    ip_row = IpRecommendationCount.find_or_create_by!(date: today, ip_address: @ip_address) { |r| r.count = 0 }
    ip_incremented = IpRecommendationCount
      .where(id: ip_row.id)
      .where("count < ?", PER_IP_DAILY_LIMIT)
      .update_all("count = count + 1")

    if ip_incremented.zero?
      # Give back the global slot — this request never actually consumed one.
      DailyRecommendationCount.where(id: global_row.id).update_all("count = count - 1")
      raise LimitReached
    end

    true
  end
end
