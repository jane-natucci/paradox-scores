require "test_helper"

class CheckEu5IconUrlsTest < ActiveSupport::TestCase
  class FakeLogger
    attr_reader :errors

    def initialize
      @errors = []
    end

    def error(message)
      @errors << message
    end
  end

  def stub_http_code(code)
    stub_module_method(Net::HTTP, :start, ->(*_args, **_kwargs) { Struct.new(:code).new(code) }) { yield }
  end

  def with_fake_logger
    original = Rails.logger
    fake = FakeLogger.new
    Rails.logger = fake
    yield fake
  ensure
    Rails.logger = original
  end

  test "does nothing when every EU5 icon URL resolves" do
    Achievement.create!(game: "eu5", steam_api_name: "ACH_1", name: "One", global_percent: 10, points: 10,
      rarity_tier: "green", synced_at: Time.current,
      icon_url: "https://shared.akamai.steamstatic.com/community_assets/images/apps/3450310/a.jpg",
      icon_gray_url: "https://shared.akamai.steamstatic.com/community_assets/images/apps/3450310/a_gray.jpg")

    with_fake_logger do |fake|
      stub_http_code("200") { CheckEu5IconUrls.call }
      assert_empty fake.errors
    end
  end

  test "logs when an EU5 icon URL is broken" do
    Achievement.create!(game: "eu5", steam_api_name: "ACH_1", name: "One", global_percent: 10, points: 10,
      rarity_tier: "green", synced_at: Time.current,
      icon_url: "https://shared.akamai.steamstatic.com/community_assets/images/apps/3450310/broken.jpg")

    with_fake_logger do |fake|
      stub_http_code("404") { CheckEu5IconUrls.call }

      assert_equal 1, fake.errors.size
      assert_includes fake.errors.first, "broken.jpg"
      assert_includes fake.errors.first, "1 broken"
    end
  end

  test "ignores achievements from other games" do
    Achievement.create!(game: "vic3", steam_api_name: "ACH_1", name: "One", global_percent: 10, points: 10,
      rarity_tier: "green", synced_at: Time.current, icon_url: "https://steamcdn-a.akamaihd.net/broken.jpg")

    stub_module_method(Net::HTTP, :start, ->(*) { raise "should never be called for a non-eu5 achievement" }) do
      assert_nil CheckEu5IconUrls.call
    end
  end
end
