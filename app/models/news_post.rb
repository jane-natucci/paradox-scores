# News shared with Achievement ChainZ (achievements.jane.berlin/news):
# the same posts, copied over word for word with their ids and timestamps.
# body is markdown, rendered and sanitized on the way out (see
# NewsHelper#render_news_body). No comments here -- there are no real
# accounts on this app; each post links its Reddit thread for discussion.
class NewsPost < ApplicationRecord
  validates :title, :body, presence: true

  scope :published, -> { where.not(published_at: nil).where(published_at: ..Time.current).order(published_at: :desc) }

  def self.latest = published.first
end
