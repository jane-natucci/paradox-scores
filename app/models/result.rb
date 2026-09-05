require "ostruct"

# A permanent, shareable snapshot of a user's score at the moment they
# calculated it -- created once per calculation (see SessionsController),
# never mutated afterward, so a shared /results/:id link keeps showing
# what it showed when it was generated even if the user's live score,
# the achievement rarity data, or the tier thresholds change later.
class Result < ApplicationRecord
  def self.snapshot(user)
    tier = ScoreTier.for(user.score)
    unlocked = user.user_achievements.includes(:achievement).order(unlocked_at: :desc)

    create!(
      game: user.game,
      steam_id: user.steam_id,
      display_name: user.display_name,
      avatar_url: user.avatar_url,
      score: user.score,
      tier_key: tier[:key],
      tier_name: tier[:name],
      unlocked_count: unlocked.count,
      total_achievements_count: Achievement.where(game: user.game).count,
      recommended_snapshot: user.recommended_achievements.map { |achievement| achievement_snapshot(achievement) },
      recommended_reason: user.recommended_reason,
      unlocked_snapshot: unlocked.map do |user_achievement|
        achievement_snapshot(user_achievement.achievement).merge("unlocked_at" => user_achievement.unlocked_at)
      end
    )
  end

  # String keys throughout, even in-memory before any DB round-trip --
  # jsonb always deserializes with string keys after a reload, so using
  # symbol keys here would behave differently before vs. after reloading.
  def self.achievement_snapshot(achievement)
    {
      "name" => achievement.name,
      "description" => achievement.description,
      "points" => achievement.points,
      "rarity_tier" => achievement.rarity_tier,
      "difficulty_points" => achievement.difficulty_points,
      "difficulty_tier" => achievement.difficulty_tier,
      "steam_api_name" => achievement.steam_api_name,
      "icon_url" => achievement.icon_url,
      "icon_gray_url" => achievement.icon_gray_url
    }
  end
  private_class_method :achievement_snapshot

  # OpenStructs so views can reuse the same partials/helpers (.name,
  # .rarity_tier, wiki_difficulty_url(achievement), etc.) as the live home
  # page uses for real Achievement/UserAchievement records.
  def recommended_achievements
    recommended_snapshot.map { |entry| OpenStruct.new(entry) }
  end

  # jsonb round-trips Time as a string, so parse it back for the view's
  # `.strftime` call. A Result built and read within the same process
  # (as in a test that doesn't reload) already holds a real Time, hence
  # the `is_a?(String)` check -- only parse when it actually is one.
  def unlocked_achievements
    unlocked_snapshot.map do |entry|
      entry = entry.merge("unlocked_at" => Time.zone.parse(entry["unlocked_at"])) if entry["unlocked_at"].is_a?(String)
      OpenStruct.new(entry)
    end
  end
end
