# Same shape as achievements' news_posts, so posts carry over unchanged
# (ids and timestamps included) -- see NewsPost.
class CreateNewsPosts < ActiveRecord::Migration[8.1]
  def change
    create_table :news_posts do |t|
      t.string :title, null: false
      t.text :body, null: false
      t.datetime :published_at
      t.timestamps
    end
    add_index :news_posts, :published_at
  end
end
