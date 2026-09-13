# Lets a migrated eu4 row remember its old, pre-migration id (see
# MigrateEu4Data) so ResultsController#show/ProfileController#show can
# still resolve old eu4.jane.berlin/results/N and /profile/N links after
# the real cutover -- those ids collide with unrelated rows already using
# the same numbers in this shared, multi-game table.
class AddLegacyIdToUsersAndResults < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :legacy_id, :integer
    add_column :results, :legacy_id, :integer

    add_index :users, [ :game, :legacy_id ], unique: true, where: "legacy_id IS NOT NULL"
    add_index :results, [ :game, :legacy_id ], unique: true, where: "legacy_id IS NOT NULL"
  end
end
