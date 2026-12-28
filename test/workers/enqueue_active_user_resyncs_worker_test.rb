require "test_helper"

class EnqueueActiveUserResyncsWorkerTest < ActiveSupport::TestCase
  def make_user(n, **attrs)
    User.create!(game: "vic3", steam_id: "76500000000#{n.to_s.rjust(6, '0')}", display_name: "U#{n}", score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x", **attrs)
  end

  def queued_ids = ResyncUserWorker.jobs.map { |job| job["args"].first }

  test "refreshes a player who came by in the last week, on the resync queue" do
    user = make_user(70, last_seen_at: 2.days.ago, synced_at: 2.days.ago)

    EnqueueActiveUserResyncsWorker.new.perform

    assert_equal [ user.id ], queued_ids
    assert_equal "resync", ResyncUserWorker.jobs.first["queue"]
  end

  test "leaves out players who haven't come by for a week, however recently they were refreshed" do
    make_user(71, last_seen_at: 8.days.ago, synced_at: 1.hour.ago)
    make_user(72, last_seen_at: nil, synced_at: 1.hour.ago)

    EnqueueActiveUserResyncsWorker.new.perform

    assert_empty ResyncUserWorker.jobs
  end

  test "the refresh itself doesn't count as coming by, so nobody stays in forever" do
    user = make_user(73, last_seen_at: 8.days.ago)
    stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
      ResyncUserWorker.new.perform(user.id)
    end

    EnqueueActiveUserResyncsWorker.new.perform

    assert_empty ResyncUserWorker.jobs
  end

  test "spreads the refreshes over most of an hour instead of starting them all at once" do
    users = 4.times.map { |i| make_user(100 + i, last_seen_at: 1.day.ago) }

    freeze_time do
      EnqueueActiveUserResyncsWorker.new.perform

      starts = ResyncUserWorker.jobs.to_h { |job| [ job["args"].first, job.fetch("at", Time.current.to_f) ] } # no "at": starts right away
      users.sort_by(&:id).each_with_index do |user, index|
        assert_in_delta (Time.current + (index * 825).seconds).to_f, starts.fetch(user.id), 1
      end
    end
  end

  test "runs once a day" do
    schedule = YAML.load_file(Rails.root.join("config/sidekiq.yml")).dig(:scheduler, :schedule, "enqueue_active_user_resyncs")

    assert_equal "EnqueueActiveUserResyncsWorker", schedule["class"]
    assert_equal "15 3 * * *", schedule["cron"]
  end

  test "the refresh queue is served after the default one, so pings never wait for refreshes" do
    queues = YAML.load_file(Rails.root.join("config/sidekiq.yml")).fetch(:queues)

    assert_equal %w[default resync], queues
    assert_equal ResyncUserWorker::QUEUE, queues.last
    assert_equal "default", EnqueueActiveUserResyncsWorker.get_sidekiq_options["queue"].to_s
  end
end
