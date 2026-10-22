# When a background refresh of this user was last put in the queue (see
# EnqueueActiveUserResyncsWorker): the record of what is queued, so one user is never
# queued twice while the first job is still waiting.
class AddResyncQueuedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :resync_queued_at, :datetime
  end
end
