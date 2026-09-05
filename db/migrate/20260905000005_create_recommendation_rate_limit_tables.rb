class CreateRecommendationRateLimitTables < ActiveRecord::Migration[8.1]
  def change
    create_table :daily_recommendation_counts do |t|
      t.date :date, null: false
      t.integer :count, null: false, default: 0

      t.timestamps
    end
    add_index :daily_recommendation_counts, :date, unique: true

    create_table :ip_recommendation_counts do |t|
      t.date :date, null: false
      t.string :ip_address, null: false
      t.integer :count, null: false, default: 0

      t.timestamps
    end
    add_index :ip_recommendation_counts, [ :date, :ip_address ], unique: true
  end
end
