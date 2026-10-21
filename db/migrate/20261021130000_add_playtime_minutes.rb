# Hours played in the game, from Steam's owned-games list (the same "Game details"
# privacy setting as achievements). Kept on the user, and snapshotted on each result
# like the score is. Null means Steam didn't say.
class AddPlaytimeMinutes < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :playtime_minutes, :integer
    add_column :results, :playtime_minutes, :integer
  end
end
