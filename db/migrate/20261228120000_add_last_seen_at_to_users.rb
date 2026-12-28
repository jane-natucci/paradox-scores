# When the player last came by: calculated, recalculated, signed in through Steam or had their year page opened
# by a person. The daily background refresh (EnqueueActiveUserResyncsWorker) only refreshes players seen in the
# last week. Filled in from the newest result and Steam sign-in each player already has.
class AddLastSeenAtToUsers < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :last_seen_at, :datetime
    add_index :users, :last_seen_at

    execute <<~SQL.squish
      UPDATE users SET last_seen_at = seen.at
      FROM (
        SELECT game, steam_id, MAX(created_at) AS at FROM (
          SELECT game, steam_id, created_at FROM results
          UNION ALL
          SELECT game, steam_id, created_at FROM steam_logins
        ) visits GROUP BY game, steam_id
      ) seen
      WHERE users.game = seen.game AND users.steam_id = seen.steam_id
    SQL
  end

  def down
    remove_column :users, :last_seen_at
  end
end
