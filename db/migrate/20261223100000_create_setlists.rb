class CreateSetlists < ActiveRecord::Migration[8.1]
  def change
    create_lists
    create_songs
  end

  private

  def create_lists
    create_table :setlists do |t|
      t.references :songbook, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.string :token, null: false
      t.timestamps
      t.index :token, unique: true
    end
  end

  def create_songs
    create_table :setlist_songs do |t|
      add_list_entry(t)
      add_song_details(t)
      add_placement(t)
    end
  end

  def add_list_entry(t)
    t.references :setlist, null: false, index: false, foreign_key: { on_delete: :cascade }
    t.integer :position, null: false
    t.string :query, limit: 200, null: false
    t.string :status, null: false, default: "pending"
    t.boolean :skipped, null: false, default: false
    t.json :candidates, null: false, default: []
  end

  def add_song_details(t)
    t.integer :source_id
    t.string :title, limit: 200
    t.string :artist, limit: 200
    t.string :album
    t.integer :duration_seconds
    t.text :lyrics
  end

  def add_placement(t)
    t.datetime :placed_at
    t.timestamps
    t.index [ :setlist_id, :position ], unique: true
    t.check_constraint "status IN ('pending', 'matched', 'check', 'pasted', 'missing')",
      name: "setlist_songs_status_supported"
  end
end
