# "I'm currently going for this one": a user's short list of achievements they
# want to unlock next, shown at the top of their profile and in their cockpit.
class CreateTrackedAchievements < ActiveRecord::Migration[8.1]
  def change
    create_table :tracked_achievements do |t|
      t.references :user, null: false, foreign_key: true
      t.references :achievement, null: false, foreign_key: true
      t.timestamps
    end
    add_index :tracked_achievements, [ :user_id, :achievement_id ], unique: true
  end
end
