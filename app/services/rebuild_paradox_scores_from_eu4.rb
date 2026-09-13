# One-off, DESTRUCTIVE rebuild: truncates achievements/users/user_achievements/
# results for EVERY game, clones eu4's data back in with its OWN original ids
# preserved exactly (so eu4.jane.berlin/results/N needs no legacy_id lookup at
# all -- paradox-scores' id IS eu4's id), re-syncs vic3/hoi4/ck3/eu5's
# achievement catalogs fresh, and re-inserts their small amount of existing
# user/result data with new ids (captured before the truncate, remapped through
# the same steam_api_name/steam_id natural-key approach as MigrateEu4Data).
#
# Chosen because vic3/hoi4/ck3/eu5 have negligible real traffic so far (few
# dozen rows total) while eu4 is the flagship app with real, already-shared
# links -- reusing eu4's own ids exactly (not just via a legacy_id fallback)
# is worth renumbering the other games for.
class RebuildParadoxScoresFromEu4
  BATCH_SIZE = 5_000
  OTHER_SLUGS = %w[vic3 hoi4 ck3 eu5].freeze

  class Eu4Record < ActiveRecord::Base
    self.abstract_class = true
  end

  class Eu4User < Eu4Record
    self.table_name = "users"
  end

  class Eu4Achievement < Eu4Record
    self.table_name = "achievements"
  end

  class Eu4UserAchievement < Eu4Record
    self.table_name = "user_achievements"
  end

  class Eu4Result < Eu4Record
    self.table_name = "results"
  end

  def self.call
    new.call
  end

  def call
    Eu4Record.establish_connection(
      adapter: "postgresql",
      host: ENV.fetch("EU4_DB_HOST"),
      port: ENV.fetch("EU4_DB_PORT", 5432),
      database: ENV.fetch("EU4_DB_NAME", "eu4"),
      username: ENV.fetch("EU4_DB_USER", "eu4"),
      password: ENV.fetch("EU4_DB_PASSWORD")
    )

    captured = capture_other_games_data

    ActiveRecord::Base.connection.execute(
      "TRUNCATE achievements, users, user_achievements, results RESTART IDENTITY CASCADE"
    )

    clone_eu4_achievements
    clone_eu4_users
    clone_eu4_user_achievements
    clone_eu4_results
    bump_sequences_above_eu4

    OTHER_SLUGS.each { |slug| SyncGameAchievements.call(Game.find_by_slug!(slug)) }
    OTHER_SLUGS.each { |slug| AssignAchievementDifficulty.call(Game.find_by_slug!(slug)) }

    restore_other_games_data(captured)

    {
      eu4: { achievements: Achievement.where(game: "eu4").count, users: User.where(game: "eu4").count,
             user_achievements: UserAchievement.joins(:user).where(users: { game: "eu4" }).count,
             results: Result.where(game: "eu4").count },
      other_games: OTHER_SLUGS.index_with do |slug|
        { achievements: Achievement.where(game: slug).count, users: User.where(game: slug).count,
          user_achievements: UserAchievement.joins(:user).where(users: { game: slug }).count,
          results: Result.where(game: slug).count }
      end
    }
  end

  private

  # Captured BEFORE the truncate -- natural keys only (steam_id/
  # steam_api_name), since every id involved is about to be wiped and
  # reassigned.
  def capture_other_games_data
    OTHER_SLUGS.index_with do |slug|
      users = User.where(game: slug).as_json
      results = Result.where(game: slug).as_json
      unlocks = UserAchievement.joins(:user, :achievement)
                                .where(users: { game: slug })
                                .pluck("users.steam_id", "achievements.steam_api_name", :unlocked_at, :created_at, :updated_at)
                                .map { |steam_id, steam_api_name, unlocked_at, created_at, updated_at|
                                  { steam_id: steam_id, steam_api_name: steam_api_name, unlocked_at: unlocked_at,
                                    created_at: created_at, updated_at: updated_at }
                                }
      # recommended/harder achievement_ids need remapping too -- capture as
      # steam_api_names now, resolved back to (new) ids after re-sync.
      achievement_steam_api_name_by_old_id = Achievement.where(game: slug).pluck(:id, :steam_api_name).to_h
      users.each do |user|
        user["recommended_steam_api_names"] = user["recommended_achievement_ids"].filter_map { |id| achievement_steam_api_name_by_old_id[id] }
        user["harder_steam_api_names"] = user["harder_achievement_ids"].filter_map { |id| achievement_steam_api_name_by_old_id[id] }
      end

      { users: users, results: results, unlocks: unlocks }
    end
  end

  def clone_eu4_achievements
    rows = Eu4Achievement.all.as_json.map { |a| a.merge("game" => "eu4") }
    Achievement.insert_all(rows) if rows.any?
  end

  def clone_eu4_users
    Eu4User.find_in_batches(batch_size: BATCH_SIZE) do |batch|
      rows = batch.map { |u| u.as_json.merge("game" => "eu4") }
      User.insert_all(rows)
    end
  end

  def clone_eu4_user_achievements
    Eu4UserAchievement.find_in_batches(batch_size: BATCH_SIZE) do |batch|
      rows = batch.map(&:as_json)
      UserAchievement.insert_all(rows)
    end
  end

  def clone_eu4_results
    Eu4Result.find_in_batches(batch_size: BATCH_SIZE) do |batch|
      rows = batch.map { |r| r.as_json.merge("game" => "eu4") }
      Result.insert_all(rows)
    end
  end

  def bump_sequences_above_eu4
    connection = ActiveRecord::Base.connection
    %w[achievements users results].each do |table|
      max_id = connection.select_value("SELECT COALESCE(MAX(id), 0) FROM #{connection.quote_table_name(table)}").to_i
      connection.execute("ALTER SEQUENCE #{connection.quote_table_name("#{table}_id_seq")} RESTART WITH #{max_id + 1}")
    end
  end

  def restore_other_games_data(captured)
    captured.each do |slug, data|
      achievement_id_by_steam_api_name = Achievement.where(game: slug).pluck(:steam_api_name, :id).to_h

      new_user_id_by_steam_id = {}
      data[:users].each do |user|
        recommended_ids = user["recommended_steam_api_names"].filter_map { |name| achievement_id_by_steam_api_name[name] }
        harder_ids = user["harder_steam_api_names"].filter_map { |name| achievement_id_by_steam_api_name[name] }

        new_user = User.create!(
          user.except("id", "recommended_steam_api_names", "harder_steam_api_names", "recommended_achievement_ids", "harder_achievement_ids")
              .merge(recommended_achievement_ids: recommended_ids, harder_achievement_ids: harder_ids)
        )
        new_user_id_by_steam_id[user["steam_id"]] = new_user.id
      end

      results_rows = data[:results].map { |r| r.except("id") }
      Result.insert_all(results_rows) if results_rows.any?

      unlock_rows = data[:unlocks].filter_map do |unlock|
        user_id = new_user_id_by_steam_id[unlock[:steam_id]]
        achievement_id = achievement_id_by_steam_api_name[unlock[:steam_api_name]]
        next unless user_id && achievement_id

        { user_id: user_id, achievement_id: achievement_id, unlocked_at: unlock[:unlocked_at],
          created_at: unlock[:created_at], updated_at: unlock[:updated_at] }
      end
      UserAchievement.insert_all(unlock_rows) if unlock_rows.any?
    end
  end
end
