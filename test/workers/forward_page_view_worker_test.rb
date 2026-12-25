require "test_helper"

class ForwardPageViewWorkerTest < ActiveSupport::TestCase
  setup { @old = ENV["SCORE_BELL_TOKEN"] }
  teardown { @old.nil? ? ENV.delete("SCORE_BELL_TOKEN") : ENV["SCORE_BELL_TOKEN"] = @old }

  VIEW = { "subdomain" => "eu4", "path" => "/", "ip" => "203.0.113.7" }.freeze

  test "posts the view, marked as this app's, to jane.berlin with the shared token" do
    ENV["SCORE_BELL_TOKEN"] = "t0ken"
    sent = []
    ForwardPageViewWorker.new.perform(VIEW, ->(url, body, token) { sent << [ url, JSON.parse(body), token ]; 201 })

    assert_equal [ [ "https://jane.berlin/beacon/page_views", VIEW.merge("app" => "paradox-scores"), "t0ken" ] ], sent
  end

  test "raises on an error answer, so Sidekiq tries again" do
    ENV["SCORE_BELL_TOKEN"] = "t0ken"
    assert_raises(JaneBerlinBell::Error) { ForwardPageViewWorker.new.perform(VIEW, ->(*) { 500 }) }
  end

  test "sends nothing without a token" do
    ENV.delete("SCORE_BELL_TOKEN")
    ForwardPageViewWorker.new.perform(VIEW, ->(*) { flunk "nothing should be sent" })
  end
end
