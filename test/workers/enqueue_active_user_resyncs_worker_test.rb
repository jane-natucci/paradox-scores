require "test_helper"

class EnqueueActiveUserResyncsWorkerTest < ActiveSupport::TestCase
  # The number of refresh jobs already waiting normally comes from Redis.
  def run_worker(pending: 0)
    stub_module_method(EnqueueActiveUserResyncsWorker, :pending, pending) { EnqueueActiveUserResyncsWorker.new.perform }
  end

  def make_user(n, synced_at:, **attrs)
    User.create!(game: "vic3", steam_id: "76500000000#{n.to_s.rjust(6, '0')}", display_name: "U#{n}", score: 0, synced_at: synced_at,
                 recommended_achievement_ids: [], recommendations_source_hash: "x", **attrs)
  end

  def queued_ids = ResyncUserWorker.jobs.map { |job| job["args"].first }

  test "enqueues a ResyncUserWorker job for a recently-active user, on the resync queue" do
    user = make_user(70, synced_at: 1.day.ago)

    run_worker

    assert_equal [ user.id ], queued_ids
    assert_equal "resync", ResyncUserWorker.jobs.first["queue"]
  end

  test "does not enqueue a user outside the active window" do
    make_user(71, synced_at: 60.days.ago)

    run_worker

    assert_empty ResyncUserWorker.jobs
  end

  test "does not enqueue a user who's never synced at all (synced_at nil)" do
    make_user(72, synced_at: nil)

    run_worker

    assert_empty ResyncUserWorker.jobs
  end

  test "queues only as many users as there is room for, oldest-synced first" do
    users = 8.times.map { |i| make_user(100 + i, synced_at: (i + 1).minutes.ago) }

    run_worker(pending: EnqueueActiveUserResyncsWorker::MAX_PENDING - 3)

    assert_equal users.last(3).map(&:id).sort, queued_ids.sort # the three synced longest ago
  end

  test "queues nothing while the line is already full" do
    make_user(110, synced_at: 1.day.ago)

    run_worker(pending: EnqueueActiveUserResyncsWorker::MAX_PENDING)

    assert_empty ResyncUserWorker.jobs
  end

  test "marks the users it queued, and doesn't queue them again until QUEUED_FOR has passed" do
    user = make_user(120, synced_at: 1.day.ago)

    run_worker
    assert_not_nil user.reload.resync_queued_at
    assert_equal [ user.id ], queued_ids

    Sidekiq::Worker.clear_all
    run_worker # the first job hasn't run, so synced_at is unchanged
    assert_empty ResyncUserWorker.jobs

    user.update!(resync_queued_at: (EnqueueActiveUserResyncsWorker::QUEUED_FOR + 1.minute).ago)
    run_worker
    assert_equal [ user.id ], queued_ids
  end

  test "users already queued are skipped over, so the next oldest take their place" do
    oldest = make_user(130, synced_at: 5.hours.ago, resync_queued_at: 1.minute.ago)
    next_oldest = make_user(131, synced_at: 4.hours.ago)

    run_worker

    assert_equal [ next_oldest.id ], queued_ids
    assert_not_includes queued_ids, oldest.id
  end

  test "the refresh queue is served after the default one, so pings never wait for refreshes" do
    queues = YAML.load_file(Rails.root.join("config/sidekiq.yml")).fetch(:queues)

    assert_equal %w[default resync], queues
    assert_equal ResyncUserWorker::QUEUE, queues.last
    assert_equal "default", EnqueueActiveUserResyncsWorker.get_sidekiq_options["queue"].to_s
  end
end
