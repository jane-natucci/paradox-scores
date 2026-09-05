# Backfills one game's difficulty_tier/difficulty_points from that game's
# wiki's editor-assessed difficulty ratings (db/data/achievement_difficulty/
# <slug>.yml -- curated data, not something Steam's API exposes, so this
# is a one-off task per game rather than part of the recurring
# SyncGameAchievements cron). Run via `bin/rails games:assign_difficulty[vic3]`
# whenever that data file is updated.
class AssignAchievementDifficulty
  DATA_DIR = Rails.root.join("db/data/achievement_difficulty")

  def self.call(game)
    new(game).call
  end

  def initialize(game)
    @game = game
  end

  def call
    tiers_by_name = YAML.load_file(DATA_DIR.join("#{game[:slug]}.yml"))
    achievements_by_normalized_name = Achievement.where(game: game[:slug]).index_by { |a| normalize(a.name) }

    tiers_by_name.each do |name, tier|
      # The wiki marks freshly-added achievements "UC" (uncategorized)
      # until an editor assesses them -- leave difficulty_tier/points nil
      # rather than crash the whole backfill; the app already falls back
      # to the achievement's rarity tier/points wherever difficulty data
      # is missing (see ApplicationHelper).
      next if tier == "uc"

      # Matched case- and punctuation-insensitively -- confirmed live on
      # Victoria 3's wiki that its title-casing sometimes disagrees with
      # Steam's actual displayName ("An Empire Under the Pun" vs Steam's
      # "An Empire under the Pun"), on top of the curly-quote/ellipsis
      # mismatches already seen with EU4. An exact match caught only
      # 15/141 Vic3 achievements; normalizing both sides catches 140/141.
      # CK3's wiki table also sprinkles in stray "!"/","/zero-width-space
      # punctuation Steam's displayName doesn't have ("They Belong in a
      # Museum!" vs "They Belong in a Museum", "Shut Up Nerge" vs "Shut
      # Up, Nerge") -- stripping punctuation entirely (not just quotes)
      # took CK3 from 169/188 to a higher match rate without ever
      # colliding two distinct achievements onto the same key (their
      # titles differ by more than punctuation).
      achievement = achievements_by_normalized_name[normalize(name)]

      if achievement
        points = Achievement::DIFFICULTY_POINTS.fetch(tier)
        achievement.update!(difficulty_tier: tier, difficulty_points: points)
      else
        Rails.logger.warn("AssignAchievementDifficulty: no #{game[:slug]} achievement found named #{name.inspect}")
      end
    end
  end

  private

  attr_reader :game

  def normalize(name)
    name.downcase.gsub(/[^[:alnum:]\s]/, "").squeeze(" ").strip
  end
end
