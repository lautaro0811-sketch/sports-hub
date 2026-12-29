class CreatePayments < ActiveRecord::Migration[8.1]
  def change
    create_table :payments do |t|
      t.references :reservation, null: false, foreign_key: true
      t.references :collected_by_user, null: true, foreign_key: { to_table: :users }
      t.decimal :amount, precision: 10, scale: 2, null: false
      t.integer :kind, null: false, default: 0
      t.integer :payment_method, null: false, default: 0
      t.datetime :paid_at, null: false
      t.text :notes

      t.timestamps
    end

    add_index :payments, [ :reservation_id, :kind ]
  end
end
