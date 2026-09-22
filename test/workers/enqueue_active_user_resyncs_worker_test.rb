require "test_helper"

class EnqueueActiveUserResyncsWorkerTest < ActiveSupport::TestCase
  test "enqueues a ResyncUserWorker job for a recently-active user" do
    user = User.create!(game: "vic3", steam_id: "76500000000000070", display_name: "Fresh", score: 0,
                         synced_at: 1.day.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")

    EnqueueActiveUserResyncsWorker.new.perform

    assert_equal [ user.id ], ResyncUserWorker.jobs.map { |job| job["args"] }.flatten
  end

  test "does not enqueue a user outside the active window" do
    User.create!(game: "vic3", steam_id: "76500000000000071", display_name: "Stale", score: 0,
                 synced_at: 60.days.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")

    EnqueueActiveUserResyncsWorker.new.perform

    assert_empty ResyncUserWorker.jobs
  end

  test "does not enqueue a user who's never synced at all (synced_at nil)" do
    User.create!(game: "vic3", steam_id: "76500000000000072", display_name: "NeverSynced", score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")

    EnqueueActiveUserResyncsWorker.new.perform

    assert_empty ResyncUserWorker.jobs
  end

  test "enqueues at most BATCH_SIZE users, oldest-synced first" do
    # Spaced by minutes, not hours -- BATCH_SIZE (1000) + 5 users spread
    # over hours would push the oldest ones outside ACTIVE_WINDOW (14
    # days = 336 hours), excluding them for an unrelated reason and
    # silently capping how many users are even eligible to test against.
    users = (EnqueueActiveUserResyncsWorker::BATCH_SIZE + 5).times.map do |i|
      User.create!(game: "vic3", steam_id: "7650000000000020#{i}", display_name: "Batch#{i}", score: 0,
                   synced_at: (i + 1).minutes.ago, recommended_achievement_ids: [], recommendations_source_hash: "x")
    end

    EnqueueActiveUserResyncsWorker.new.perform

    enqueued_ids = ResyncUserWorker.jobs.map { |job| job["args"].first }
    assert_equal EnqueueActiveUserResyncsWorker::BATCH_SIZE, enqueued_ids.size

    # The oldest-synced users (highest index, furthest in the past) are the
    # ones that should have been enqueued; the 5 most-recently-synced ones
    # should not appear.
    untouched = users.first(5)
    untouched.each { |user| assert_not_includes enqueued_ids, user.id }
  end
end
