require "test_helper"

class RingBellForResultWorkerTest < ActiveSupport::TestCase
  setup { @old = ENV["SCORE_BELL_TOKEN"] }
  teardown { @old.nil? ? ENV.delete("SCORE_BELL_TOKEN") : ENV["SCORE_BELL_TOKEN"] = @old }

  def result_for(game)
    Result.create!(game:, steam_id: "76500000000000777", display_name: "SlayVoo", score: 6750, tier_key: "violet",
                   tier_name: "Master", unlocked_count: 1, total_achievements_count: 1, recommended_snapshot: [], unlocked_snapshot: [])
  end

  def rung_for(result, *source)
    rung = []
    stub_module_method(JaneBerlinBell, :ring, ->(**args) { rung << args }) do
      RingBellForResultWorker.new.perform(result.id, *source)
    end
    rung
  end

  test "rings the bell with the player, the game, the score and the result's own page" do
    ENV["SCORE_BELL_TOKEN"] = "t0ken"
    result = result_for("hoi4")

    assert_equal [ { game: "Hearts of Iron IV", player: "SlayVoo", score: 6750, tier: "Master", source: "calculated",
                     result_url: "https://hoi4.pdxscore.com/results/#{result.id}" } ], rung_for(result)
  end

  test "tells the bell when a visit to the year page refreshed the score" do
    ENV["SCORE_BELL_TOKEN"] = "t0ken"

    assert_equal [ "visit" ], rung_for(result_for("eu4"), "visit").map { _1[:source] }
  end

  test "does nothing when the bell isn't set up, or the result has gone" do
    ENV.delete("SCORE_BELL_TOKEN")
    assert_empty rung_for(result_for("hoi4"))

    ENV["SCORE_BELL_TOKEN"] = "t0ken"
    gone = result_for("vic3")
    gone.destroy!
    assert_empty rung_for(gone)
  end
end

class JaneBerlinBellTest < ActiveSupport::TestCase
  setup { @old = ENV["SCORE_BELL_TOKEN"] }
  teardown { @old.nil? ? ENV.delete("SCORE_BELL_TOKEN") : ENV["SCORE_BELL_TOKEN"] = @old }

  ARGS = { game: "Hearts of Iron IV", player: "SlayVoo", score: 6750, tier: "Master", result_url: "https://hoi4.jane.berlin/results/1" }.freeze

  test "posts the entry as JSON with the token, to jane.berlin's bell" do
    ENV["SCORE_BELL_TOKEN"] = "t0ken"
    seen = nil
    JaneBerlinBell.ring(**ARGS, http_post: ->(url, body, token) { seen = [ url, JSON.parse(body), token ]; 201 })

    assert_equal "https://jane.berlin/home/notifications/score_results", seen[0]
    assert_equal({ "game" => "Hearts of Iron IV", "player" => "SlayVoo", "score" => 6750, "tier" => "Master",
                   "url" => "https://hoi4.jane.berlin/results/1", "source" => "calculated" }, seen[1])
    assert_equal "t0ken", seen[2]
  end

  test "raises on a refusal, so the job retries, without the token in the message" do
    ENV["SCORE_BELL_TOKEN"] = "t0ken"
    error = assert_raises(JaneBerlinBell::Error) { JaneBerlinBell.ring(**ARGS, http_post: ->(*) { 401 }) }

    assert_no_match "t0ken", error.message
  end

  test "refuses to send without a token" do
    ENV.delete("SCORE_BELL_TOKEN")

    assert_raises(JaneBerlinBell::Error) { JaneBerlinBell.ring(**ARGS, http_post: ->(*) { flunk "sent" }) }
  end
end
