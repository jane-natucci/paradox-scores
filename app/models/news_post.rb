# News shared with Achievement ChainZ (achievements.jane.berlin/news):
# the same posts, copied over word for word with their ids and timestamps.
# body is markdown, rendered and sanitized on the way out (see
# NewsHelper#render_news_body). Players who sign in through Steam (see
# SteamLoginsController -- the profile-URL "login" proves nothing) can give a post
# a thumbs-up and leave comments.
class NewsPost < ApplicationRecord
  has_many :likes, class_name: "NewsLike", dependent: :destroy
  has_many :comments, class_name: "NewsComment", dependent: :destroy

  validates :title, :body, presence: true

  scope :published, -> { where.not(published_at: nil).where(published_at: ..Time.current).order(published_at: :desc) }

  def self.latest = published.first
end
