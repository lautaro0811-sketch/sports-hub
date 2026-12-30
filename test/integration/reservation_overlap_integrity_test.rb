require "test_helper"

class ReservationOverlapIntegrityTest < ActiveSupport::TestCase
  self.fixture_table_names = []
  self.use_transactional_tests = false

  setup do
    @sport = Sport.find_or_create_by!(name: "Pádel Integridad Solapamiento")
    @complex = SportsComplex.find_or_create_by!(name: "Complejo Integridad Solapamiento") do |complex|
      complex.address = "Calle 1"
      complex.city = "La Plata"
    end
    @court = Court.find_or_create_by!(name: "Cancha Integridad Solapamiento") do |court|
      court.sports_complex = @complex
      court.sport = @sport
      court.surface_type = "Sintético"
      court.base_price = 30000
      court.is_active = true
    end
    @court.update!(
      sports_complex: @complex,
      sport: @sport,
      surface_type: "Sintético",
      base_price: 30000,
      is_active: true
    )
    @client = User.find_or_create_by!(email: "cliente_integridad_solapamiento@sportshub.com") do |user|
      user.name = "Cliente Integridad"
      user.password = "password123"
      user.role = :client
    end
    @client.update!(name: "Cliente Integridad", password: "password123", role: :client)
    @date = 20.days.from_now.to_date
  end

  teardown do
    court_ids = Court.where(sports_complex_id: @complex.id).ids
    reservation_ids = Reservation.where(court_id: court_ids).ids
    Payment.where(reservation_id: reservation_ids).delete_all
    Reservation.where(court_id: court_ids).delete_all
  end

  test "reservas consecutivas se permiten" do
    create_reservation(start_time: "18:00", end_time: "19:00")
    second = create_reservation(start_time: "19:00", end_time: "20:00")

    assert second.persisted?
  end

  test "solapamiento parcial se rechaza" do
    create_reservation(start_time: "18:00", end_time: "19:00")
    overlapping = build_reservation(start_time: "18:30", end_time: "19:30")

    assert_not overlapping.valid?
    assert_includes overlapping.errors.full_messages.join(", "), "ya se encuentra reservada"
  end

  test "solapamiento completo se rechaza" do
    create_reservation(start_time: "18:00", end_time: "19:00")
    overlapping = build_reservation(start_time: "18:00", end_time: "19:00")

    assert_not overlapping.valid?
  end

  test "distintas canchas se permiten" do
    create_reservation(start_time: "18:00", end_time: "19:00")
    other_court = Court.create!(
      name: "Cancha Distinta Integridad",
      sports_complex: @complex,
      sport: @sport,
      surface_type: "Sintético",
      base_price: 30000,
      is_active: true
    )
    second = build_reservation(court: other_court, start_time: "18:00", end_time: "19:00")

    assert second.valid?
  end

  test "distintas fechas se permiten" do
    create_reservation(start_time: "18:00", end_time: "19:00")
    second = build_reservation(reservation_date: @date + 1.day, start_time: "18:00", end_time: "19:00")

    assert second.valid?
  end

  test "reservas canceladas no bloquean" do
    create_reservation(start_time: "18:00", end_time: "19:00", status: :cancelled)
    active = build_reservation(start_time: "18:00", end_time: "19:00", status: :confirmed)

    assert active.valid?
  end

  test "actualizar sin cambiar horario no genera falso conflicto" do
    reservation = create_reservation(start_time: "18:00", end_time: "19:00")

    assert reservation.update(contact_name: "Contacto actualizado")
  end

  test "modificar hacia horario ocupado se rechaza" do
    create_reservation(start_time: "18:00", end_time: "19:00")
    reservation = create_reservation(start_time: "19:00", end_time: "20:00")
    reservation.assign_attributes(start_time: "18:30", end_time: "19:30")

    assert_not reservation.valid?
  end

  test "triggers estan presentes" do
    trigger_names = ActiveRecord::Base.connection.select_values(<<~SQL)
      SELECT name
      FROM sqlite_master
      WHERE type = 'trigger'
        AND tbl_name = 'reservations'
      ORDER BY name
    SQL

    assert_includes trigger_names, "reservations_overlap_insert"
    assert_includes trigger_names, "reservations_overlap_update"
  end

  test "INSERT SQL directo superpuesto falla" do
    create_reservation(start_time: "18:00", end_time: "19:00")

    assert_raises(ActiveRecord::StatementInvalid) do
      direct_insert(start_time: "18:30", end_time: "19:30", status: 1)
    end
  end

  test "UPDATE SQL directo superpuesto falla" do
    create_reservation(start_time: "18:00", end_time: "19:00")
    second = create_reservation(start_time: "19:00", end_time: "20:00")

    assert_raises(ActiveRecord::StatementInvalid) do
      ActiveRecord::Base.connection.execute(<<~SQL.squish)
        UPDATE reservations
        SET start_time = '18:30:00', end_time = '19:30:00'
        WHERE id = #{second.id}
      SQL
    end
  end

  test "UPDATE SQL directo propio horario no genera conflicto" do
    reservation = create_reservation(start_time: "18:00", end_time: "19:00")

    ActiveRecord::Base.connection.execute(<<~SQL.squish)
      UPDATE reservations
      SET contact_name = 'Actualizado'
      WHERE id = #{reservation.id}
    SQL
    assert_equal "Actualizado", reservation.reload.contact_name

    ActiveRecord::Base.connection.execute(<<~SQL.squish)
      UPDATE reservations
      SET start_time = '18:00:00'
      WHERE id = #{reservation.id}
    SQL
    assert_equal "18:00:00", reservation.reload.start_time.strftime("%H:%M:%S")
  end

  test "transaccion inmediata anidada falla explicitamente" do
    ActiveRecord::Base.transaction do
      assert_raises(Reservations::ImmediateTransaction::NestedTransactionError) do
        Reservations::ImmediateTransaction.with_immediate { nil }
      end
    end
  end

  private

  def create_reservation(court: @court, reservation_date: @date, start_time:, end_time:, status: :confirmed)
    build_reservation(
      court: court,
      reservation_date: reservation_date,
      start_time: start_time,
      end_time: end_time,
      status: status
    ).tap(&:save!)
  end

  def build_reservation(court: @court, reservation_date: @date, start_time:, end_time:, status: :confirmed)
    Reservation.new(
      user: @client,
      court: court,
      reservation_date: reservation_date,
      start_time: start_time,
      end_time: end_time,
      status: status
    )
  end

  def direct_insert(start_time:, end_time:, status:)
    now = Time.current.utc.strftime("%Y-%m-%d %H:%M:%S")
    ActiveRecord::Base.connection.execute(<<~SQL.squish)
      INSERT INTO reservations
        (court_id, user_id, reservation_date, start_time, end_time, status,
         payment_status, created_at, updated_at)
      VALUES
        (#{@court.id}, #{@client.id}, '#{@date}', '#{start_time}:00', '#{end_time}:00',
         #{status}, 0, '#{now}', '#{now}')
    SQL
  end
end
