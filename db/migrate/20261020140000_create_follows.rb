# "I follow this player": their unlocks and calculations show up in the follower's
# cockpit timeline. Both ends are User rows, which are per game, so a follow never
# crosses games.
class CreateFollows < ActiveRecord::Migration[8.1]
  def change
    create_table :follows do |t|
      t.references :follower, null: false, foreign_key: { to_table: :users }
      t.references :followed, null: false, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :follows, [ :follower_id, :followed_id ], unique: true
  end
end
