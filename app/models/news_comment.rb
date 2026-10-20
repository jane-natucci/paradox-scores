# A comment on a news post by a signed-in (Steam-verified) player. Plain text only:
# it is escaped when shown, never rendered as HTML or markdown.
class NewsComment < ApplicationRecord
  MAX_LENGTH = 1000
  MIN_GAP = 30.seconds # one comment per player per half minute, against spam
  AVATAR_HOST = %r{\Ahttps://[\w-]+(\.[\w-]+)*\.steamstatic\.com/[\w./-]+\z} # Steam's image hosts, and nothing else

  belongs_to :news_post

  before_validation { self.body = body.to_s.strip }

  validates :steam_id, :display_name, presence: true
  validates :body, presence: true, length: { maximum: MAX_LENGTH }
  validates :avatar_url, format: { with: AVATAR_HOST }, allow_nil: true
  validate :not_too_soon, on: :create

  scope :oldest_first, -> { order(:created_at, :id) }

  private

  def not_too_soon
    return if steam_id.blank?
    return unless NewsComment.where(steam_id: steam_id).where(created_at: MIN_GAP.ago..).exists?

    errors.add(:base, "Please wait a moment before commenting again.")
  end
end
