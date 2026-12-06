require "test_helper"

class NotifyNewResultWorkerTest < ActiveSupport::TestCase
  setup { @old = ENV["NTFY_TOPIC"] }
  teardown { @old.nil? ? ENV.delete("NTFY_TOPIC") : ENV["NTFY_TOPIC"] = @old }

  def result_for(game, score: 6750, tier_name: "Master")
    Result.create!(game:, steam_id: "76500000000000777", display_name: "Somebody Named", score:, tier_key: "violet",
                   tier_name:, unlocked_count: 1, total_achievements_count: 1, recommended_snapshot: [], unlocked_snapshot: [])
  end

  def sent_for(result)
    sent = []
    stub_module_method(Ntfy, :publish, ->(title:, message:) { sent << [ title, message ] }) do
      NotifyNewResultWorker.new.perform(result.id)
    end
    sent
  end

  test "sends the game and the score, nothing that names the player" do
    ENV["NTFY_TOPIC"] = "t-opic-123456"

    assert_equal [ [ "📊 New Hearts of Iron IV score", "6750 (Master)" ] ], sent_for(result_for("hoi4"))
    assert_equal [ [ "📊 New EU4 score", "3130 (Veteran)" ] ], sent_for(result_for("eu4", score: 3130, tier_name: "Veteran"))
  end

  test "does nothing when ntfy isn't set up" do
    ENV.delete("NTFY_TOPIC")

    assert_empty sent_for(result_for("hoi4"))
  end

  test "does nothing for a result that has gone" do
    ENV["NTFY_TOPIC"] = "t-opic-123456"
    result = result_for("hoi4")
    result.destroy!

    assert_empty sent_for(result)
  end

  test "enqueue_for queues only a just-created result, and never mine" do
    fresh = result_for("hoi4")
    NotifyNewResultWorker.enqueue_for(fresh, owner_steam_ids: [])
    NotifyNewResultWorker.enqueue_for(Result.find(fresh.id), owner_steam_ids: [])
    NotifyNewResultWorker.enqueue_for(result_for("vic3"), owner_steam_ids: [ "76500000000000777" ])

    assert_equal [ [ fresh.id ] ], NotifyNewResultWorker.jobs.map { _1["args"] }
    assert_equal [ [ fresh.id ] ], RingBellForResultWorker.jobs.map { _1["args"] }, "and the jane.berlin bell, alongside"
  end
end
