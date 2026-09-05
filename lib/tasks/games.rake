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
end
