class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :game, null: false
      t.string :steam_id, null: false
      t.string :display_name
      t.string :avatar_url
      t.integer :score, null: false, default: 0
      t.integer :recommended_achievement_ids, array: true, null: false, default: []
      t.text :recommended_reason
      t.string :recommendations_source_hash
      t.datetime :recommended_at
      t.datetime :synced_at

      t.timestamps
    end

    add_index :users, [ :game, :steam_id ], unique: true
  end
end
