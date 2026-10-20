# An achievement a player has marked "I'm currently going for this". A short list on
# purpose (LIMIT): it is a focus, not a wishlist.
class TrackedAchievement < ApplicationRecord
  LIMIT = 3

  belongs_to :user
  belongs_to :achievement

  validates :achievement_id, uniqueness: { scope: :user_id }
  validate :same_game
  validate :not_unlocked_yet, on: :create
  validate :under_limit, on: :create

  private

  def same_game
    return unless user && achievement

    errors.add(:achievement, "belongs to a different game") unless achievement.game == user.game
  end

  def not_unlocked_yet
    return unless user && achievement

    errors.add(:achievement, "is already unlocked") if user.user_achievements.exists?(achievement_id: achievement_id)
  end

  def under_limit
    return unless user

    errors.add(:base, "You can track up to #{LIMIT} achievements. Remove one first.") if user.tracked_achievements.count >= LIMIT
  end
end
