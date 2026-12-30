class ProtectReservationOverlaps < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      CREATE TRIGGER reservations_overlap_insert
      BEFORE INSERT ON reservations
      WHEN NEW.status IS NOT 2
        AND EXISTS (
          SELECT 1
          FROM reservations AS existing
          WHERE existing.court_id = NEW.court_id
            AND existing.reservation_date = NEW.reservation_date
            AND existing.status IS NOT 2
            AND time(existing.start_time) < time(NEW.end_time)
            AND time(existing.end_time) > time(NEW.start_time)
        )
      BEGIN
        SELECT RAISE(ABORT, 'reservation overlap');
      END;
    SQL

    execute <<~SQL
      CREATE TRIGGER reservations_overlap_update
      BEFORE UPDATE ON reservations
      WHEN NEW.status IS NOT 2
        AND (
          OLD.court_id IS NOT NEW.court_id
          OR OLD.reservation_date IS NOT NEW.reservation_date
          OR OLD.start_time IS NOT NEW.start_time
          OR OLD.end_time IS NOT NEW.end_time
          OR (OLD.status IS 2 AND NEW.status IS NOT 2)
        )
        AND EXISTS (
          SELECT 1
          FROM reservations AS existing
          WHERE existing.id <> NEW.id
            AND existing.court_id = NEW.court_id
            AND existing.reservation_date = NEW.reservation_date
            AND existing.status IS NOT 2
            AND time(existing.start_time) < time(NEW.end_time)
            AND time(existing.end_time) > time(NEW.start_time)
        )
      BEGIN
        SELECT RAISE(ABORT, 'reservation overlap');
      END;
    SQL
  end

  def down
    execute "DROP TRIGGER IF EXISTS reservations_overlap_update"
    execute "DROP TRIGGER IF EXISTS reservations_overlap_insert"
  end
end
