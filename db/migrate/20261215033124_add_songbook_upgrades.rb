class AddSongbookUpgrades < ActiveRecord::Migration[8.1]
  def change
    # The database default preserves the allowance of every existing book.
    add_column :songbooks, :free_song_limit, :integer, default: 25, null: false
    add_column :songbooks, :upgraded_at, :datetime

    create_table :songbook_purchases do |t|
      add_checkout_references(t)
      add_payment_details(t)
      t.timestamps
      add_purchase_constraints(t)
    end
  end

  private

  def add_checkout_references(t)
    t.references :songbook, index: { unique: true }, foreign_key: { on_delete: :nullify }
    t.string :reference, null: false
    t.string :browser_key, null: false
    t.string :checkout_session_id
    t.string :payment_intent_id
  end

  def add_purchase_constraints(t)
    t.index :reference, unique: true
    t.index :checkout_session_id, unique: true
    t.index :payment_intent_id, unique: true
    t.check_constraint "amount_cents > 0", name: "songbook_purchase_amount"
    t.check_constraint "paid_at IS NULL OR (checkout_session_id IS NOT NULL AND payment_intent_id IS NOT NULL)",
      name: "songbook_purchase_payment"
  end

  def add_payment_details(t)
    t.integer :amount_cents, null: false
    t.string :currency, null: false
    t.datetime :paid_at
  end
end
