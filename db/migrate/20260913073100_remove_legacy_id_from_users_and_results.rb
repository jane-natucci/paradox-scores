# legacy_id existed only to let a migrated eu4 row whose old id collided
# with an unrelated row resolve pre-migration eu4.jane.berlin links --
# superseded when the migration was redone as an exact 1-to-1 id clone
# (RebuildParadoxScoresFromEu4), so eu4's own ids need no fallback at all.
class RemoveLegacyIdFromUsersAndResults < ActiveRecord::Migration[8.1]
  def change
    remove_index :users, [ :game, :legacy_id ]
    remove_index :results, [ :game, :legacy_id ]

    remove_column :users, :legacy_id, :integer
    remove_column :results, :legacy_id, :integer
  end
end
