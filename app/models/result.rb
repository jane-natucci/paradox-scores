require "ostruct"

# A permanent, shareable snapshot of a user's score at the moment they
# calculated it -- created once per calculation (see SessionsController),
# never mutated afterward, so a shared /results/:id link keeps showing
# what it showed when it was generated even if the user's live score,
# the achievement rarity data, or the tier thresholds change later.
class Result < ApplicationRecord
  # Login and "Request recalculation" both used to call .snapshot
  # unconditionally, creating a brand new (identical) Result every single
  # time someone re-pasted their profile link or hit the button with
  # nothing actually unlocked since -- confirmed live, one player with 6
  # near-duplicate results in a row. Reuses the existing latest Result
  # instead whenever nothing's changed. unlocked_count equality is a
  # reliable stand-in for "the exact same achievement set" here (not
  # just "close enough"): Steam achievements only ever get unlocked, never
  # revoked, so a player's count can't drop or hold steady while the
  # underlying set changes underneath it.
  # Early EU4 results (before the scoring rework) are obsolete: colours and different
  # per-achievement points, snapshots with no wiki difficulty -- and the very first
  # ones with no unlock snapshot at all although they counted unlocks. Lists of
  # calculations leave them out (the result pages themselves still open, for old
  # shared links). Current ones either carry difficulty in their unlocks or really
  # had nothing unlocked.
  scope :current_scoring, lambda {
    where("(jsonb_array_length(unlocked_snapshot) > 0 AND jsonb_exists(unlocked_snapshot->0, 'difficulty_tier')) " \
          "OR (jsonb_array_length(unlocked_snapshot) = 0 AND unlocked_count = 0)")
  }

  # Also not reused when it has no recommendations although the player now has some: results saved by an old bug
  # (babababa's from October 2026) would otherwise stay incomplete until the player's next unlock.
  def self.snapshot_or_reuse(user)
    latest = where(steam_id: user.steam_id, game: user.game).order(created_at: :desc).first
    complete = latest && (latest.recommended_snapshot.any? || user.recommended_achievement_ids.blank?)
    return latest if complete && latest.unlocked_count == user.achievements.count

    snapshot(user)
  end

  def self.snapshot(user)
    tier = ScoreTier.for(user.score)
    # NULLS LAST -- see AchievementsController#show's identical fix for
    # why a plain `order(unlocked_at: :desc)` is wrong here: Steam doesn't
    # always report an unlock timestamp, and Postgres's default for DESC
    # sorts those NULLs first, not last.
    unlocked = user.user_achievements.includes(:achievement).order(Arel.sql("unlocked_at DESC NULLS LAST"))

    create!(
      game: user.game,
      steam_id: user.steam_id,
      display_name: user.display_name,
      avatar_url: user.avatar_url,
      score: user.score,
      tier_key: tier[:key],
      tier_name: tier[:name],
      unlocked_count: unlocked.count,
      playtime_minutes: user.playtime_minutes,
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
    recommended_snapshot.map { |entry| OpenStruct.new(with_live_icons(entry)) }
  end

  def harder_achievements
    harder_snapshot.map { |entry| OpenStruct.new(with_live_icons(entry)) }
  end

  # Fills in harder_snapshot/harder_reason after the fact -- the only
  # exception to this model otherwise never being mutated post-creation
  # (see the class comment). Called once, the first time anyone requests
  # "something harder" while viewing this specific result (see
  # ResultsController#harder); harder_snapshot.present? afterward is what
  # #show checks to decide whether to render them automatically instead of
  # just the request button.
  def populate_harder!(achievement_ids, reason)
    achievements = Achievement.where(id: achievement_ids).index_by(&:id).values_at(*achievement_ids).compact
    update!(
      harder_snapshot: achievements.map { |achievement| self.class.send(:achievement_snapshot, achievement) },
      harder_reason: reason
    )
  end

  # jsonb round-trips Time as a string, so parse it back for the view's
  # `.strftime` call. A Result built and read within the same process
  # (as in a test that doesn't reload) already holds a real Time, hence
  # the `is_a?(String)` check -- only parse when it actually is one.
  def unlocked_achievements
    unlocked_snapshot.map do |entry|
      entry = entry.merge("unlocked_at" => Time.zone.parse(entry["unlocked_at"])) if entry["unlocked_at"].is_a?(String)
      OpenStruct.new(with_live_icons(entry))
    end
  end

  private

  # A snapshot keeps the icon URLs Steam gave when it was taken. When Steam later
  # retires that image domain for a game (see SyncGameAchievements), point the
  # old result's icons at the live one too, at read time -- the stored snapshot
  # itself stays as it was.
  def with_live_icons(entry)
    entry.merge(
      "icon_url" => SyncGameAchievements.live_icon_url(entry["icon_url"], game),
      "icon_gray_url" => SyncGameAchievements.live_icon_url(entry["icon_gray_url"], game)
    )
  end
end
