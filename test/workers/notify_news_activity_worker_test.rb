require "test_helper"

class NotifyNewsActivityWorkerTest < ActiveSupport::TestCase
  setup { @old = ENV["NTFY_TOPIC"] }
  teardown { @old.nil? ? ENV.delete("NTFY_TOPIC") : ENV["NTFY_TOPIC"] = @old }

  test "sends the generic text for a comment and for a like" do
    ENV["NTFY_TOPIC"] = "t-opic-123456"
    sent = []
    stub_module_method(Ntfy, :publish, ->(title:, message:) { sent << [ title, message ] }) do
      NotifyNewsActivityWorker.new.perform("comment")
      NotifyNewsActivityWorker.new.perform("like")
    end

    assert_equal [ [ "💬 News post", "Someone left a comment" ], [ "👍 News post", "Someone gave it a thumbs-up" ] ], sent
  end

  test "does nothing when ntfy isn't set up" do
    ENV.delete("NTFY_TOPIC")
    called = false
    stub_module_method(Ntfy, :publish, ->(**) { called = true }) do
      NotifyNewsActivityWorker.new.perform("comment")
    end

    assert_not called
  end
end

class NtfyTest < ActiveSupport::TestCase
  test "publishes JSON with the topic in the body, and no link or click target" do
    ENV["NTFY_TOPIC"] = "t-opic-123456"
    seen = nil
    Ntfy.publish(title: "t", message: "m", http_post: ->(server, body) { seen = [ server, JSON.parse(body) ]; 200 })

    assert_equal "https://ntfy.sh", seen[0]
    assert_equal({ "topic" => "t-opic-123456", "title" => "t", "message" => "m", "priority" => 3 }, seen[1])
  ensure
    ENV.delete("NTFY_TOPIC")
  end

  test "an error never contains the topic" do
    ENV["NTFY_TOPIC"] = "very-secret-topic"
    error = assert_raises(Ntfy::Error) { Ntfy.publish(title: "t", message: "m", http_post: ->(*) { 500 }) }

    assert_no_match(/very-secret-topic/, error.message)
  ensure
    ENV.delete("NTFY_TOPIC")
  end

  test "without a topic (no NTFY_TOPIC, and the credentials only count in production) it isn't configured" do
    ENV.delete("NTFY_TOPIC")

    assert_not Ntfy.configured?
  end
end
