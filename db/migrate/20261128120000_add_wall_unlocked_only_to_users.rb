# The owner's choice for their Achievement Wall: every achievement (false,
# the default) or only the ones they've unlocked. Shown the same way to
# every visitor.
class AddWallUnlockedOnlyToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :wall_unlocked_only, :boolean, default: false, null: false
  end
end
