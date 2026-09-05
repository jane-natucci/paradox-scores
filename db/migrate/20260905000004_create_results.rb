class CreateResults < ActiveRecord::Migration[8.1]
  def change
    create_table :results do |t|
      t.string :game, null: false
      t.string :steam_id, null: false
      t.string :display_name, null: false
      t.string :avatar_url
      t.integer :score, null: false
      t.string :tier_key, null: false
      t.string :tier_name, null: false
      t.integer :unlocked_count, null: false
      t.integer :total_achievements_count, null: false
      t.jsonb :recommended_snapshot, null: false, default: []
      t.text :recommended_reason
      t.jsonb :unlocked_snapshot, null: false, default: []

      t.timestamps
    end

    add_index :results, :steam_id
    add_index :results, :created_at
  end
end
