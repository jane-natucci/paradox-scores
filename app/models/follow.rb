class Follow < ApplicationRecord
  LIMIT = 200

  belongs_to :follower, class_name: "User"
  belongs_to :followed, class_name: "User"

  validates :followed_id, uniqueness: { scope: :follower_id }
  validate :not_yourself
  validate :same_game
  validate :under_limit, on: :create

  private

  def not_yourself
    errors.add(:base, "You can't follow yourself.") if follower_id && follower_id == followed_id
  end

  def same_game
    return unless follower && followed

    errors.add(:base, "That player is in a different game.") unless follower.game == followed.game
  end

  def under_limit
    return unless follower

    errors.add(:base, "You can follow up to #{LIMIT} players.") if follower.follows.count >= LIMIT
  end
end
