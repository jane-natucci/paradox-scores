class User < ApplicationRecord
  has_many :user_achievements, dependent: :destroy
  has_many :achievements, through: :user_achievements
  has_many :bug_reports, dependent: :destroy
  has_many :follows, foreign_key: :follower_id, inverse_of: :follower, dependent: :destroy
  has_many :followed_users, through: :follows, source: :followed
  has_many :follower_links, class_name: "Follow", foreign_key: :followed_id, inverse_of: :followed, dependent: :destroy
  has_many :tracked_achievements, -> { order(:created_at) }, dependent: :destroy

  # The same real Steam account gets a separate row per game it's scored
  # in (see the umbrella-app plan) -- steam_id is only unique within a
  # game, not globally.
  # The player came by (see last_seen_at): the daily background refresh keeps them up to date for a week.
  def seen!
    update_column(:last_seen_at, Time.current)
  end

  def game_config
    Game.find_by_slug!(game)
  end

  def recommended_achievements
    return Achievement.none if recommended_achievement_ids.blank?

    Achievement.where(id: recommended_achievement_ids)
               .index_by(&:id)
               .values_at(*recommended_achievement_ids)
               .compact
  end

  # Live counterpart to Result#harder_achievements -- that one is a frozen
  # snapshot (fine, since a shared result is meant to stay historical), but
  # the home page shows this user's current state, so it excludes any pick
  # they've since unlocked normally rather than showing it as still-to-do.
  # There's no recompute-on-load for harder_achievement_ids the way
  # RecommendNextAchievements has for recommended_achievement_ids (asking
  # "something harder" stays an explicit, user-initiated action), so this
  # exclusion is the only staleness guard in place.
  def harder_achievements
    return Achievement.none if harder_achievement_ids.blank?

    Achievement.where(id: harder_achievement_ids - achievement_ids)
               .index_by(&:id)
               .values_at(*harder_achievement_ids)
               .compact
  end
end
