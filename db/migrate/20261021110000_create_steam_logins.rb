# A log of who signed in through Steam and where, so "has anyone but me ever used the
# cockpit?" has an exact answer. Just the Steam id (already public), the game site and
# the time: no name, no avatar, no IP.
class CreateSteamLogins < ActiveRecord::Migration[8.1]
  def change
    create_table :steam_logins do |t|
      t.string :steam_id, null: false
      t.string :game, null: false
      t.timestamps
    end
    add_index :steam_logins, [ :steam_id, :created_at ]
  end
end
