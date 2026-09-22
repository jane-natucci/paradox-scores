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

  desc "DESTRUCTIVE, one-off: truncates achievements/users/user_achievements/results for EVERY game and rebuilds from scratch so eu4's ids match its own app exactly, then re-syncs and re-inserts vic3/hoi4/ck3/eu5's (small) existing data with new ids -- see RebuildParadoxScoresFromEu4. Needs EU4_DB_HOST/EU4_DB_PORT/EU4_DB_NAME/EU4_DB_USER/EU4_DB_PASSWORD env vars pointing at eu4's own database. NOT idempotent -- run once."
  task :rebuild_from_eu4, [] => :environment do
    puts RebuildParadoxScoresFromEu4.call.inspect
  end

  desc "One-off: syncs+snapshots every eu4 user who never completed a sync or whose score predates the difficulty-scoring cutover (see BackfillEu4Results). Real Steam/OpenAI calls, ~2s/user -- safe to re-run (only ever touches users still matching the criteria). Defaults to a dry run (count only); pass dry_run=false to actually run it."
  task :backfill_eu4_results, [ :dry_run ] => :environment do |_t, args|
    dry_run = args[:dry_run] != "false"
    puts "Running with dry_run=#{dry_run}"
    puts BackfillEu4Results.call(dry_run: dry_run).inspect
  end

  desc "Checks EU5's achievement icon URLs are still resolving (see CheckEu5IconUrls) -- alerts via Sentry if any broke"
  task check_eu5_icon_urls: :environment do
    CheckEu5IconUrls.call
  end

  desc "Re-syncs a small batch of recently-active users' Steam data so the homepage's cross-game 'Recent unlocks' feed shows real activity without needing a visitor to show up (see ResyncActiveUsers -- never snapshots a Result, unlike the removed cron this replaces)"
  task resync_active_users: :environment do
    # A successful ResyncActiveUsers run has nothing to raise/Sentry-report
    # on its own -- without an explicit line here, a cron run that worked
    # exactly as intended leaves literally nothing in
    # resync_paradox_scores_active_users.log (confirmed live: this is
    # exactly why that log only ever showed an unrelated boot warning,
    # never any real progress). Rails' own logger already goes to STDOUT
    # in production (see config/environments/production.rb), which
    # `docker exec`'s stdout -- and so the cron script's own `>> log
    # 2>&1` -- both inherit.
    puts "ResyncActiveUsers: #{ResyncActiveUsers.call}"
  end
end
