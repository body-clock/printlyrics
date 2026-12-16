class AddBestFitToSongbookEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :songbook_entries, :best_fit, :boolean, default: false, null: false
  end
end
