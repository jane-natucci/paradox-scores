class CreateAchievements < ActiveRecord::Migration[8.1]
  def change
    create_table :achievements do |t|
      t.string :game, null: false
      t.string :steam_api_name, null: false
      t.string :name, null: false
      t.text :description
      t.string :icon_url
      t.string :icon_gray_url
      t.decimal :global_percent, precision: 6, scale: 3, null: false
      t.integer :points, null: false, default: 0
      t.string :rarity_tier, null: false
      t.string :difficulty_tier
      t.integer :difficulty_points
      t.datetime :synced_at, null: false

      t.timestamps
    end

    add_index :achievements, [ :game, :steam_api_name ], unique: true
  end
end
