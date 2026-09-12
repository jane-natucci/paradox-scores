class AddHarderSuggestionsToUsersAndResults < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :harder_achievement_ids, :integer, array: true, null: false, default: []
    add_column :users, :harder_reason, :text

    # Nil/empty means "never requested" -- Result#show checks this to decide
    # whether to render the harder achievements or just the request button
    # (see ResultsController#harder). Unlike recommended_snapshot/
    # recommended_reason, these two are allowed to be filled in after the
    # Result already exists, since the request naturally happens after
    # landing on the page.
    add_column :results, :harder_snapshot, :jsonb, null: false, default: []
    add_column :results, :harder_reason, :text
  end
end
