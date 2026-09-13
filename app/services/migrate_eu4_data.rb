# One-off, idempotent migration of eu4's real historical production data
# into paradox-scores as game: "eu4". Reads eu4's own Postgres database
# directly via a second connection (credentials supplied only when this
# task runs -- see lib/tasks/games.rake) rather than a two-process
# export/import or a dblink/fdw extension, since both databases live on
# the same Postgres server.
#
# Row ids never carry over -- eu4's own primary keys mean nothing in this
# shared, multi-game table -- remapped instead via natural keys
# (steam_api_name for achievements, steam_id for users). Every migrated
# row also gets legacy_id set to its old eu4 id, so ResultsController#show/
# ProfileController#show can still resolve pre-migration
# eu4.jane.berlin/results/N and /profile/N links.
#
# Safe to re-run: a user whose steam_id already has a paradox-scores "eu4"
# row (e.g. from logging into eu4upgrade.jane.berlin during validation) is
# left alone -- their live-synced data is already fresher than eu4's
# frozen-at-migration-time snapshot -- and every insert uses ON CONFLICT
# DO NOTHING against the same natural-key indexes. Known limitation: if a
# run crashes after migrating a user but before their user_achievements, a
# re-run won't retry those specific unlocks (the user already exists, so
# they're skipped) -- acceptable for a one-off, supervised migration.
class MigrateEu4Data
  BATCH_SIZE = 5_000

  # Connection deliberately NOT established at class-body load time --
  # production eager-loads every app/services file at boot
  # (config.eager_load = true), so an ENV.fetch here (no default, and
  # these vars are only ever supplied for this one-off task's invocation)
  # would crash the whole app on every deploy. Connected lazily instead,
  # only when this service actually runs -- see .call below.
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

  def self.call(dry_run: true)
    new(dry_run: dry_run).call
  end

  def initialize(dry_run:)
    @dry_run = dry_run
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

    eu4_achievement_id_to_new_id, unmapped_count = build_achievement_id_map

    users_migrated, users_skipped = migrate_users(eu4_achievement_id_to_new_id)
    user_achievements_migrated = migrate_user_achievements(eu4_achievement_id_to_new_id)
    results_migrated = migrate_results

    {
      dry_run: @dry_run,
      users_migrated: users_migrated,
      users_skipped_existing: users_skipped,
      user_achievements_migrated: user_achievements_migrated,
      results_migrated: results_migrated,
      unmapped_achievements: unmapped_count
    }
  end

  private

  def build_achievement_id_map
    achievement_id_by_steam_api_name = Achievement.where(game: "eu4").pluck(:steam_api_name, :id).to_h
    eu4_id_to_steam_api_name = Eu4Achievement.pluck(:id, :steam_api_name)

    map = {}
    unmapped = 0
    eu4_id_to_steam_api_name.each do |old_id, steam_api_name|
      new_id = achievement_id_by_steam_api_name[steam_api_name]
      if new_id
        map[old_id] = new_id
      else
        unmapped += 1
      end
    end
    [ map, unmapped ]
  end

  def migrate_users(eu4_achievement_id_to_new_id)
    eu4_users = Eu4User.all.to_a
    eu4_steam_ids = eu4_users.map(&:steam_id)
    existing_steam_ids = User.where(game: "eu4", steam_id: eu4_steam_ids).pluck(:steam_id).to_set
    @newly_migrated_steam_ids = eu4_steam_ids.to_set - existing_steam_ids

    rows = eu4_users.filter_map do |eu4_user|
      next unless @newly_migrated_steam_ids.include?(eu4_user.steam_id)

      {
        game: "eu4", legacy_id: eu4_user.id, steam_id: eu4_user.steam_id,
        display_name: eu4_user.display_name, avatar_url: eu4_user.avatar_url,
        score: eu4_user.score, synced_at: eu4_user.synced_at,
        recommended_achievement_ids: remap(eu4_user.recommended_achievement_ids, eu4_achievement_id_to_new_id),
        recommended_reason: eu4_user.recommended_reason, recommended_at: eu4_user.recommended_at,
        recommendations_source_hash: eu4_user.recommendations_source_hash,
        harder_achievement_ids: remap(eu4_user.harder_achievement_ids, eu4_achievement_id_to_new_id),
        harder_reason: eu4_user.harder_reason,
        created_at: eu4_user.created_at, updated_at: eu4_user.updated_at
      }
    end

    User.insert_all(rows, unique_by: :index_users_on_game_and_steam_id) if rows.any? && !@dry_run

    # A skipped (already-existing) user still needs their old eu4 id
    # stamped -- otherwise pre-migration eu4.jane.berlin/profile/N links
    # for exactly these accounts (the ones real enough to have already
    # logged into eu4upgrade.jane.berlin during validation) never resolve.
    # Only legacy_id changes here -- their live-synced data is untouched.
    unless @dry_run
      eu4_users.each do |eu4_user|
        next unless existing_steam_ids.include?(eu4_user.steam_id)

        User.where(game: "eu4", steam_id: eu4_user.steam_id).update_all(legacy_id: eu4_user.id)
      end
    end

    [ rows.size, existing_steam_ids.size ]
  end

  def migrate_user_achievements(eu4_achievement_id_to_new_id)
    return 0 if @newly_migrated_steam_ids.blank?

    eu4_user_id_by_steam_id = Eu4User.where(steam_id: @newly_migrated_steam_ids.to_a).pluck(:steam_id, :id).to_h
    eu4_steam_id_by_eu4_user_id = eu4_user_id_by_steam_id.invert

    # Keyed by steam_id (not the new paradox-scores user_id) deliberately --
    # in a dry run, migrate_users hasn't actually inserted anything, so
    # there IS no new user_id to look up yet. Counting here has to work
    # the same whether or not the insert actually happened.
    candidates = Eu4UserAchievement.where(user_id: eu4_user_id_by_steam_id.values)
                                    .pluck(:user_id, :achievement_id, :unlocked_at, :created_at, :updated_at)
                                    .filter_map do |eu4_user_id, eu4_achievement_id, unlocked_at, created_at, updated_at|
      new_achievement_id = eu4_achievement_id_to_new_id[eu4_achievement_id]
      next unless new_achievement_id

      { steam_id: eu4_steam_id_by_eu4_user_id[eu4_user_id], achievement_id: new_achievement_id,
        unlocked_at: unlocked_at, created_at: created_at, updated_at: updated_at }
    end

    unless @dry_run
      new_user_id_by_steam_id = User.where(game: "eu4", steam_id: @newly_migrated_steam_ids.to_a).pluck(:steam_id, :id).to_h
      rows = candidates.map { |row| row.merge(user_id: new_user_id_by_steam_id.fetch(row.delete(:steam_id))) }
      # One insert_all for the full ~130k-row batch built a single giant SQL
      # statement that hammered this memory-constrained host hard enough to
      # make it briefly unresponsive -- chunk it instead.
      rows.each_slice(BATCH_SIZE) do |batch|
        UserAchievement.insert_all(batch, unique_by: :index_user_achievements_on_user_id_and_achievement_id)
      end
    end

    candidates.size
  end

  def migrate_results
    columns = %i[id steam_id display_name avatar_url score tier_key tier_name total_achievements_count
                 unlocked_count recommended_reason recommended_snapshot harder_reason harder_snapshot
                 unlocked_snapshot created_at updated_at]

    rows = Eu4Result.pluck(*columns).map do |values|
      attrs = columns.zip(values).to_h
      legacy_id = attrs.delete(:id)
      attrs.merge(game: "eu4", legacy_id: legacy_id)
    end

    Result.insert_all(rows, unique_by: :index_results_on_game_and_legacy_id) if rows.any? && !@dry_run
    rows.size
  end

  def remap(old_ids, mapping)
    old_ids.filter_map { |id| mapping[id] }
  end
end
