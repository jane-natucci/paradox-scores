# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_28_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "achievements", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "difficulty_points"
    t.string "difficulty_tier"
    t.string "game", null: false
    t.decimal "global_percent", precision: 6, scale: 3, null: false
    t.string "icon_gray_url"
    t.string "icon_url"
    t.string "name", null: false
    t.integer "points", default: 0, null: false
    t.string "rarity_tier", null: false
    t.string "steam_api_name", null: false
    t.datetime "synced_at", null: false
    t.datetime "updated_at", null: false
    t.index ["game", "steam_api_name"], name: "index_achievements_on_game_and_steam_api_name", unique: true
  end

  create_table "bug_reports", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "message", null: false
    t.string "page_url"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_bug_reports_on_user_id"
  end

  create_table "daily_recommendation_counts", force: :cascade do |t|
    t.integer "count", default: 0, null: false
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.datetime "updated_at", null: false
    t.index ["date"], name: "index_daily_recommendation_counts_on_date", unique: true
  end

  create_table "follows", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "followed_id", null: false
    t.bigint "follower_id", null: false
    t.datetime "updated_at", null: false
    t.index ["followed_id"], name: "index_follows_on_followed_id"
    t.index ["follower_id", "followed_id"], name: "index_follows_on_follower_id_and_followed_id", unique: true
    t.index ["follower_id"], name: "index_follows_on_follower_id"
  end

  create_table "ip_recommendation_counts", force: :cascade do |t|
    t.integer "count", default: 0, null: false
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.string "ip_address", null: false
    t.datetime "updated_at", null: false
    t.index ["date", "ip_address"], name: "index_ip_recommendation_counts_on_date_and_ip_address", unique: true
  end

  create_table "news_comments", force: :cascade do |t|
    t.string "avatar_url"
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.string "display_name", null: false
    t.bigint "news_post_id", null: false
    t.string "steam_id", null: false
    t.datetime "updated_at", null: false
    t.index ["news_post_id"], name: "index_news_comments_on_news_post_id"
    t.index ["steam_id", "created_at"], name: "index_news_comments_on_steam_id_and_created_at"
  end

  create_table "news_likes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "news_post_id", null: false
    t.string "steam_id", null: false
    t.datetime "updated_at", null: false
    t.index ["news_post_id", "steam_id"], name: "index_news_likes_on_news_post_id_and_steam_id", unique: true
    t.index ["news_post_id"], name: "index_news_likes_on_news_post_id"
  end

  create_table "news_posts", force: :cascade do |t|
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "published_at"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["published_at"], name: "index_news_posts_on_published_at"
  end

  create_table "results", force: :cascade do |t|
    t.string "avatar_url"
    t.datetime "created_at", null: false
    t.string "display_name", null: false
    t.string "game", null: false
    t.text "harder_reason"
    t.jsonb "harder_snapshot", default: [], null: false
    t.integer "playtime_minutes"
    t.text "recommended_reason"
    t.jsonb "recommended_snapshot", default: [], null: false
    t.integer "score", null: false
    t.string "steam_id", null: false
    t.string "tier_key", null: false
    t.string "tier_name", null: false
    t.integer "total_achievements_count", null: false
    t.integer "unlocked_count", null: false
    t.jsonb "unlocked_snapshot", default: [], null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_results_on_created_at"
    t.index ["steam_id"], name: "index_results_on_steam_id"
  end

  create_table "steam_logins", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "game", null: false
    t.string "steam_id", null: false
    t.datetime "updated_at", null: false
    t.index ["steam_id", "created_at"], name: "index_steam_logins_on_steam_id_and_created_at"
  end

  create_table "tracked_achievements", force: :cascade do |t|
    t.bigint "achievement_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["achievement_id"], name: "index_tracked_achievements_on_achievement_id"
    t.index ["user_id", "achievement_id"], name: "index_tracked_achievements_on_user_id_and_achievement_id", unique: true
    t.index ["user_id"], name: "index_tracked_achievements_on_user_id"
  end

  create_table "user_achievements", force: :cascade do |t|
    t.bigint "achievement_id", null: false
    t.datetime "created_at", null: false
    t.datetime "unlocked_at"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["achievement_id"], name: "index_user_achievements_on_achievement_id"
    t.index ["user_id", "achievement_id"], name: "index_user_achievements_on_user_id_and_achievement_id", unique: true
    t.index ["user_id", "unlocked_at"], name: "index_user_achievements_on_user_id_and_unlocked_at"
    t.index ["user_id"], name: "index_user_achievements_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "avatar_url"
    t.datetime "created_at", null: false
    t.string "display_name"
    t.string "game", null: false
    t.integer "harder_achievement_ids", default: [], null: false, array: true
    t.text "harder_reason"
    t.integer "playtime_minutes"
    t.string "recommendations_source_hash"
    t.integer "recommended_achievement_ids", default: [], null: false, array: true
    t.datetime "recommended_at"
    t.text "recommended_reason"
    t.datetime "resync_queued_at"
    t.integer "score", default: 0, null: false
    t.string "steam_id", null: false
    t.datetime "synced_at"
    t.datetime "updated_at", null: false
    t.boolean "wall_unlocked_only", default: false, null: false
    t.datetime "last_seen_at"
    t.index ["game", "steam_id"], name: "index_users_on_game_and_steam_id", unique: true
    t.index ["last_seen_at"], name: "index_users_on_last_seen_at"
  end

  add_foreign_key "bug_reports", "users"
  add_foreign_key "follows", "users", column: "followed_id"
  add_foreign_key "follows", "users", column: "follower_id"
  add_foreign_key "news_comments", "news_posts"
  add_foreign_key "news_likes", "news_posts"
  add_foreign_key "tracked_achievements", "achievements"
  add_foreign_key "tracked_achievements", "users"
  add_foreign_key "user_achievements", "achievements"
  add_foreign_key "user_achievements", "users"
end
