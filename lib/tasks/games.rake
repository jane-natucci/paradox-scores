namespace :games do
  def each_game(slug)
    slug.present? ? [ Game.find_by_slug!(slug) ] : Game::ALL
  end

  desc "Sync a game's achievement schema + global rarity percentages from Steam, and recompute its points (arg: game slug, e.g. vic3; omit to sync every game)"
  task :sync_achievements, [ :slug ] => :environment do |_t, args|
    each_game(args[:slug]).each { |game| SyncGameAchievements.call(game) }
  end

  desc "Assign a game's achievement difficulty tier/points from db/data/achievement_difficulty/<slug>.yml (the wiki's editor-assessed ratings -- not Steam data, so this is a one-off backfill, not part of the recurring sync). Arg: game slug; omit for every game"
  task :assign_difficulty, [ :slug ] => :environment do |_t, args|
    each_game(args[:slug]).each { |game| AssignAchievementDifficulty.call(game) }
  end

  desc "One-off migration of eu4's real historical data into this app as game: \"eu4\" (idempotent, safe to re-run -- see MigrateEu4Data). Needs EU4_DB_HOST/EU4_DB_PORT/EU4_DB_NAME/EU4_DB_USER/EU4_DB_PASSWORD env vars pointing at eu4's own database. Defaults to a dry run (no writes); pass dry_run=false to actually write."
  task :migrate_eu4_data, [ :dry_run ] => :environment do |_t, args|
    dry_run = args[:dry_run] != "false"
    puts "Running with dry_run=#{dry_run}"
    puts MigrateEu4Data.call(dry_run: dry_run).inspect
  end

  desc "DESTRUCTIVE, one-off: truncates achievements/users/user_achievements/results for EVERY game and rebuilds from scratch so eu4's ids match its own app exactly, then re-syncs and re-inserts vic3/hoi4/ck3/eu5's (small) existing data with new ids -- see RebuildParadoxScoresFromEu4. Needs the same EU4_DB_* env vars as migrate_eu4_data. NOT idempotent -- run once."
  task :rebuild_from_eu4, [] => :environment do
    puts RebuildParadoxScoresFromEu4.call.inspect
  end
end
