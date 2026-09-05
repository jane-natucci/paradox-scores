require "test_helper"

class RecommendationRateLimiterTest < ActiveSupport::TestCase
  test "allows requests under both the global and per-IP limits" do
    assert RecommendationRateLimiter.consume!("1.2.3.4")
    assert_equal 1, DailyRecommendationCount.find_by(date: Date.current).count
    assert_equal 1, IpRecommendationCount.find_by(date: Date.current, ip_address: "1.2.3.4").count
  end

  test "raises once the global daily limit is reached, regardless of IP" do
    DailyRecommendationCount.create!(date: Date.current, count: RecommendationRateLimiter::GLOBAL_DAILY_LIMIT)

    assert_raises(RecommendationRateLimiter::LimitReached) { RecommendationRateLimiter.consume!("1.2.3.4") }
  end

  test "raises once that IP's own daily limit is reached, without touching other IPs" do
    IpRecommendationCount.create!(date: Date.current, ip_address: "1.2.3.4", count: RecommendationRateLimiter::PER_IP_DAILY_LIMIT)

    assert_raises(RecommendationRateLimiter::LimitReached) { RecommendationRateLimiter.consume!("1.2.3.4") }
    assert RecommendationRateLimiter.consume!("5.6.7.8")
  end

  test "does not consume a global slot when the per-IP limit rejects the request" do
    IpRecommendationCount.create!(date: Date.current, ip_address: "1.2.3.4", count: RecommendationRateLimiter::PER_IP_DAILY_LIMIT)

    assert_raises(RecommendationRateLimiter::LimitReached) { RecommendationRateLimiter.consume!("1.2.3.4") }
    assert_equal 0, DailyRecommendationCount.find_by(date: Date.current)&.count.to_i
  end
end
