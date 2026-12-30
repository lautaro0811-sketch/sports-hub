class ProtectPaymentsFromUpdateDelete < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      CREATE TRIGGER IF NOT EXISTS payments_immutable_update
      BEFORE UPDATE ON payments
      BEGIN
        SELECT RAISE(ABORT, 'payments are immutable');
      END;
    SQL

    execute <<~SQL
      CREATE TRIGGER IF NOT EXISTS payments_immutable_delete
      BEFORE DELETE ON payments
      BEGIN
        SELECT RAISE(ABORT, 'payments are immutable');
      END;
    SQL
  end

  def down
    execute "DROP TRIGGER IF EXISTS payments_immutable_update"
    execute "DROP TRIGGER IF EXISTS payments_immutable_delete"
  end
end
