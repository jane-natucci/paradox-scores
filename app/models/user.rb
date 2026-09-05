class User < ApplicationRecord
  has_many :user_achievements, dependent: :destroy
  has_many :achievements, through: :user_achievements

  # The same real Steam account gets a separate row per game it's scored
  # in (see the umbrella-app plan) -- steam_id is only unique within a
  # game, not globally.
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
end
