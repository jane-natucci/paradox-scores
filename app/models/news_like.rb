# A thumbs-up on a news post from a signed-in (Steam-verified) player: one per
# player per post, toggled on and off from the news page.
class NewsLike < ApplicationRecord
  belongs_to :news_post

  validates :steam_id, presence: true, uniqueness: { scope: :news_post_id }
end
