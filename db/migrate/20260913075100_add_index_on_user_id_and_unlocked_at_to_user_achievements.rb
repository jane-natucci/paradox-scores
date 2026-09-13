# Ported from eu4 -- feeds the leaderboard's ROW_NUMBER() OVER
# (PARTITION BY user_id ORDER BY unlocked_at DESC) query directly.
# Confirmed on eu4's own production data: without this index that query
# sorted 60k+ rows in ~1s; with it, ~2k rows in ~0.15s.
class AddIndexOnUserIdAndUnlockedAtToUserAchievements < ActiveRecord::Migration[8.1]
  def change
    add_index :user_achievements, [ :user_id, :unlocked_at ]
  end
end
