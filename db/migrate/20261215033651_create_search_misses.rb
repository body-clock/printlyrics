class CreateSearchMisses < ActiveRecord::Migration[8.1]
  def change
    create_table :search_misses do |t|
      t.string :query, limit: 200, null: false
      add_search_diagnostics(t)
      t.boolean :in_songbook, null: false
      t.integer :visit_sheet_count, null: false
      t.datetime :created_at, null: false

      t.index :created_at
    end
  end

  private

  def add_search_diagnostics(t)
    t.json :attempts, null: false
    t.integer :elapsed_ms, null: false
    t.boolean :deadline_reached, null: false
  end
end
