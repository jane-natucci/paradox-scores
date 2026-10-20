class CreateNewsLikesAndComments < ActiveRecord::Migration[8.1]
  def change
    # One thumbs-up per verified Steam account per news post.
    create_table :news_likes do |t|
      t.references :news_post, null: false, foreign_key: true
      t.string :steam_id, null: false
      t.timestamps
    end
    add_index :news_likes, [ :news_post_id, :steam_id ], unique: true

    # A comment by a verified Steam account. The name and avatar are copied when it's
    # written, so it still reads the same if the person renames themselves later.
    create_table :news_comments do |t|
      t.references :news_post, null: false, foreign_key: true
      t.string :steam_id, null: false
      t.string :display_name, null: false
      t.string :avatar_url
      t.text :body, null: false
      t.timestamps
    end
    add_index :news_comments, [ :steam_id, :created_at ]
  end
end
