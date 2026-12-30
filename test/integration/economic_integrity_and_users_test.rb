require "test_helper"

class EconomicIntegrityAndUsersTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  setup do
    @sport = Sport.find_or_create_by!(name: "Tenis Integridad")

    @complex_a = SportsComplex.create!(name: "Complejo Integridad A", address: "Calle 1", city: "La Plata")
    @complex_b = SportsComplex.create!(name: "Complejo Integridad B", address: "Calle 2", city: "Gonnet")

    @court_equal = Court.create!(
      name: "Cancha Igual Seña",
      sports_complex: @complex_a,
      sport: @sport,
      surface_type: "Polvo",
      base_price: 6000,
      is_active: true
    )

    @court_high = Court.create!(
      name: "Cancha Alta",
      sports_complex: @complex_a,
      sport: @sport,
      surface_type: "Polvo",
      base_price: 20000,
      is_active: true
    )

    @court_cheap = Court.create!(
      name: "Cancha Barata",
      sports_complex: @complex_a,
      sport: @sport,
      surface_type: "Polvo",
      base_price: 5000,
      is_active: true
    )

    @court_other = Court.create!(
      name: "Cancha Ajena",
      sports_complex: @complex_b,
      sport: @sport,
      surface_type: "Polvo",
      base_price: 15000,
      is_active: true
    )

    @admin = User.create!(
      name: "Admin Integridad",
      email: "admin_int@sportshub.com",
      password: "password123",
      role: :admin
    )

    @reception_a = User.create!(
      name: "Recepcion Integridad A",
      email: "recepcion_int_a@sportshub.com",
      password: "password123",
      role: :reception,
      sports_complex: @complex_a
    )

    @client = User.create!(
      name: "Cliente Integridad",
      email: "cliente_int@sportshub.com",
      password: "password123",
      role: :client
    )

    @paid_res = Reservation.create!(
      user: @client,
      court: @court_high,
      reservation_date: 4.days.from_now.to_date,
      start_time: "18:00",
      end_time: "19:00",
      status: :confirmed,
      payment_status: :paid,
      deposit_amount: 6000,
      deposit_paid_at: 2.hours.ago
    )
    @paid_deposit = Payment.create!(
      reservation: @paid_res,
      collected_by_user: @reception_a,
      amount: 6000,
      kind: :deposit,
      payment_method: :mercado_pago,
      paid_at: 2.hours.ago
    )
    @paid_balance = Payment.create!(
      reservation: @paid_res,
      collected_by_user: @reception_a,
      amount: 14000,
      kind: :remaining_balance,
      payment_method: :efectivo,
      paid_at: 1.hour.ago
    )

    @partial_res = Reservation.create!(
      user: @client,
      court: @court_high,
      reservation_date: 5.days.from_now.to_date,
      start_time: "18:00",
      end_time: "19:00",
      status: :confirmed,
      payment_status: :partially_paid,
      deposit_amount: 6000,
      deposit_paid_at: 1.hour.ago
    )
    @partial_deposit = Payment.create!(
      reservation: @partial_res,
      collected_by_user: @reception_a,
      amount: 6000,
      kind: :deposit,
      payment_method: :transferencia,
      paid_at: 1.hour.ago
    )
  end

  def login_web(user)
    post login_path, params: { email: user.email, password: "password123" }
  end

  def api_headers(user)
    { "Authorization" => "Bearer #{JsonWebToken.encode(user_id: user.id)}", "Accept" => "application/json" }
  end

  # ── Reservas pagadas ──

  test "admin no puede cambiar cancha, fecha u horario de reserva pagada" do
    login_web(@admin)

    patch admin_reservation_path(@paid_res), params: { reservation: { court_id: @court_cheap.id } }
    assert_response :unprocessable_entity
    assert_equal @court_high.id, @paid_res.reload.court_id
    assert_equal 20000.0, @paid_res.total_price.to_f

    patch admin_reservation_path(@paid_res), params: { reservation: { reservation_date: 6.days.from_now.to_date } }
    assert_response :unprocessable_entity
    assert_equal 4.days.from_now.to_date, @paid_res.reload.reservation_date

    patch admin_reservation_path(@paid_res), params: { reservation: { start_time: "20:00", end_time: "21:00" } }
    assert_response :unprocessable_entity
    assert_equal "18:00", @paid_res.reload.start_time.strftime("%H:%M")
    assert_equal 2, @paid_res.payments.count
  end

  test "reception tampoco puede cambiar condiciones economicas de reserva pagada pero si contacto" do
    login_web(@reception_a)

    patch admin_reservation_path(@paid_res), params: { reservation: { court_id: @court_cheap.id } }
    assert_response :unprocessable_entity
    assert_equal @court_high.id, @paid_res.reload.court_id

    patch admin_reservation_path(@paid_res), params: { reservation: { contact_name: "Contacto Actualizado", contact_phone: "2215559999" } }
    assert_redirected_to admin_reservation_path(@paid_res)
    @paid_res.reload
    assert_equal "Contacto Actualizado", @paid_res.contact_name
    assert_equal "2215559999", @paid_res.contact_phone
    assert_equal 20000.0, @paid_res.total_price.to_f
    assert_equal 2, @paid_res.payments.count
  end

  # ── Reservas parcialmente pagadas ──

  test "permite cambiar cancha de reserva partially_paid cuando nuevo precio es igual a la sena" do
    login_web(@reception_a)

    assert_no_difference("Payment.count") do
      patch admin_reservation_path(@partial_res), params: { reservation: { court_id: @court_equal.id } }
    end
    assert_redirected_to admin_reservation_path(@partial_res)
    @partial_res.reload
    assert_equal @court_equal.id, @partial_res.court_id
    assert_equal 6000.0, @partial_res.total_price.to_f
    assert_equal 6000.0, @partial_res.recorded_deposit_amount.to_f
    assert_equal 6000.0, @partial_res.total_paid_amount.to_f
    assert_equal 0.0, @partial_res.remaining_balance.to_f
    assert @partial_res.paid?
    assert_not @partial_res.can_collect_remaining?
    assert_equal 1, @partial_res.payments.count
    assert_equal 6000.0, @partial_deposit.reload.amount.to_f

    collect_result = Reservations::CollectRemainingService.new(
      reservation: @partial_res,
      actor: @reception_a,
      payment_method: :efectivo
    ).call
    assert_not collect_result.success?
    assert_equal 1, @partial_res.payments.count
  end

  test "permite cambiar fecha y horario de partially_paid cuando nuevo precio es superior a la sena" do
    login_web(@reception_a)

    assert_no_difference("Payment.count") do
      patch admin_reservation_path(@partial_res), params: {
        reservation: {
          reservation_date: 7.days.from_now.to_date,
          start_time: "18:00",
          end_time: "20:00"
        }
      }
    end
    assert_redirected_to admin_reservation_path(@partial_res)
    @partial_res.reload
    assert_equal 40000.0, @partial_res.total_price.to_f
    assert_equal 34000.0, @partial_res.remaining_balance.to_f
    assert @partial_res.partially_paid?
    assert_equal 6000.0, @partial_deposit.reload.amount.to_f
  end

  test "rechaza cambio de partially_paid cuando nuevo precio es inferior a la sena sin cambios parciales" do
    login_web(@reception_a)

    patch admin_reservation_path(@partial_res), params: {
      reservation: {
        court_id: @court_cheap.id,
        contact_name: "No Debe Guardarse"
      }
    }
    assert_response :unprocessable_entity
    @partial_res.reload
    assert_equal @court_high.id, @partial_res.court_id
    assert_equal 20000.0, @partial_res.total_price.to_f
    assert_nil @partial_res.contact_name
    assert_equal 14000.0, @partial_res.remaining_balance.to_f
    assert_equal 1, @partial_res.payments.count
  end

  # ── Inmutabilidad de Payment ──

  test "Payment rechaza update y destroy y permite create legitimo" do
    assert_not @partial_deposit.update(amount: 100)
    assert_includes @partial_deposit.errors[:base].join, "inmutables"
    assert_equal 6000.0, @partial_deposit.reload.amount.to_f

    assert_not @partial_deposit.destroy
    assert_includes @partial_deposit.errors[:base].join, "inmutables"
    assert Payment.exists?(@partial_deposit.id)

    assert_difference("Payment.count", 1) do
      Payment.create!(
        reservation: @partial_res,
        collected_by_user: @reception_a,
        amount: 14000,
        kind: :remaining_balance,
        payment_method: :efectivo,
        paid_at: Time.current
      )
    end
  end

  test "triggers SQLite bloquean update_all y delete_all de pagos" do
    trigger_names = ActiveRecord::Base.connection.select_values(<<~SQL)
      SELECT name
      FROM sqlite_master
      WHERE type = 'trigger'
        AND tbl_name = 'payments'
      ORDER BY name
    SQL
    assert_includes trigger_names, "payments_immutable_update"
    assert_includes trigger_names, "payments_immutable_delete"

    assert_raises(ActiveRecord::StatementInvalid) do
      Payment.where(id: @partial_deposit.id).update_all(amount: 100)
    end
    assert_equal 6000.0, @partial_deposit.reload.amount.to_f

    assert_raises(ActiveRecord::StatementInvalid) do
      Payment.where(id: @partial_deposit.id).delete_all
    end
    assert Payment.exists?(@partial_deposit.id)

    assert_raises(ActiveRecord::StatementInvalid) do
      ActiveRecord::Base.connection.execute(
        "UPDATE payments SET amount = 100 WHERE id = #{@partial_deposit.id}"
      )
    end
    assert_equal 6000.0, @partial_deposit.reload.amount.to_f

    assert_raises(ActiveRecord::StatementInvalid) do
      ActiveRecord::Base.connection.execute(
        "DELETE FROM payments WHERE id = #{@partial_deposit.id}"
      )
    end
    assert Payment.exists?(@partial_deposit.id)
  end

  test "destruir una reserva con pagos no elimina sus pagos" do
    assert_no_difference("Payment.count") do
      assert_not @partial_res.destroy
    end
    assert Reservation.exists?(@partial_res.id)
    assert Payment.exists?(@partial_deposit.id)
  end

  # ── Baja lógica de usuarios ──

  test "usuarios nuevos quedan activos por defecto y la baja logica conserva reservas, pagos y auditoria" do
    assert @reception_a.active?
    assert @client.active?

    login_web(@admin)
    patch deactivate_admin_user_path(@reception_a)
    assert_redirected_to admin_users_path

    @reception_a.reload
    assert_not @reception_a.active?
    assert Reservation.exists?(@paid_res.id)
    assert Payment.exists?(@paid_deposit.id)
    assert_equal @reception_a.id, @paid_deposit.reload.collected_by_user_id

    patch deactivate_admin_user_path(@client)
    assert_redirected_to admin_users_path
    assert_not @client.reload.active?
    assert Reservation.exists?(@paid_res.id)
  end

  test "usuario inactivo no puede iniciar sesion ni ejecutar operaciones protegidas" do
    @reception_a.deactivate!
    post login_path, params: { email: @reception_a.email, password: "password123" }
    assert_response :forbidden
    assert_not @reception_a.reload.active?

    get admin_reservations_path(format: :json)
    assert_response :unauthorized

    @client.deactivate!
    post api_v1_auth_login_url, params: { email: @client.email, password: "password123" }
    assert_response :forbidden
    assert_not @client.reload.active?

    get api_v1_reservations_url, headers: api_headers(@client)
    assert_response :unauthorized
  end

  test "reactivacion es explicita y exclusiva de admin" do
    @reception_a.deactivate!
    login_web(@admin)
    patch activate_admin_user_path(@reception_a)
    assert_redirected_to admin_users_path
    assert @reception_a.reload.active?

    login_web(@reception_a)
    assert_redirected_to admin_root_path
  end

  # ── Protección de IDs (404 uniforme) ──

  test "reception recibe 404 uniforme para recursos ajenos e inexistentes sin filtrar datos" do
    other_res = Reservation.create!(
      user: @client,
      court: @court_other,
      reservation_date: 4.days.from_now.to_date,
      start_time: "19:00",
      end_time: "20:00",
      status: :confirmed
    )

    login_web(@reception_a)

    get admin_reservation_path(other_res, format: :json)
    assert_response :not_found
    assert_not_includes response.body, @court_other.name

    get admin_reservation_path(999_999, format: :json)
    assert_response :not_found

    get admin_court_time_slots_path(@court_other)
    assert_response :not_found
    assert_not_includes response.body, @court_other.name

    get admin_court_time_slots_path(999_999)
    assert_response :not_found

    get admin_reservation_path(@paid_res, format: :json)
    assert_response :ok
    assert_equal @paid_res.id, response.parsed_body["id"]
  end

  # ── Regresión auditoría ──

  test "reserva cancelada no puede modificarse en update" do
    @partial_res.update!(status: :cancelled, cancelled_by_user: @admin, cancelled_at: Time.current, cancellation_reason: "Cancelada")

    login_web(@reception_a)
    assert_no_difference("Payment.count") do
      patch admin_reservation_path(@partial_res), params: {
        reservation: {
          court_id: @court_equal.id,
          contact_name: "Intento Sobre Cancelada"
        }
      }
    end
    assert_redirected_to admin_reservation_path(@partial_res)

    @partial_res.reload
    assert @partial_res.cancelled?
    assert_equal @court_high.id, @partial_res.court_id
    assert_equal 20000.0, @partial_res.total_price.to_f
    assert_nil @partial_res.contact_name
    assert_equal 1, @partial_res.payments.count
  end

  test "reserva historica solo con deposit_amount contabiliza correctamente la sena antes y despues del cobro" do
    legacy_res = Reservation.create!(
      user: @client,
      court: @court_high,
      reservation_date: 8.days.from_now.to_date,
      start_time: "18:00",
      end_time: "19:00",
      status: :confirmed,
      payment_status: :partially_paid,
      deposit_amount: 6000,
      deposit_paid_at: 2.days.ago
    )

    assert_equal 0, legacy_res.payments.count
    assert_equal 6000.0, legacy_res.recorded_deposit_amount.to_f
    assert_equal 6000.0, legacy_res.total_paid_amount.to_f
    assert_equal 14000.0, legacy_res.remaining_balance.to_f

    result = Reservations::CollectRemainingService.new(
      reservation: legacy_res,
      actor: @reception_a,
      payment_method: :efectivo,
      notes: "Cobro saldo histórico"
    ).call

    assert result.success?
    legacy_res.reload
    assert legacy_res.paid?
    assert_equal 6000.0, legacy_res.deposit_amount.to_f
    assert_equal 6000.0, legacy_res.recorded_deposit_amount.to_f
    assert_equal 20000.0, legacy_res.total_paid_amount.to_f
    assert_equal 0.0, legacy_res.remaining_balance.to_f
    assert_equal 1, legacy_res.payments.count
    assert legacy_res.payments.first.remaining_balance?
    assert_equal 14000.0, legacy_res.payments.first.amount.to_f

    # Cuando sí existe Payment(kind: :deposit), no se duplica deposit_amount
    assert_equal 6000.0, @partial_res.recorded_deposit_amount.to_f
    assert_equal 6000.0, @partial_res.total_paid_amount.to_f
    assert_equal 14000.0, @partial_res.remaining_balance.to_f
  end

  test "sesion web y JWT emitidos previamente dejan de funcionar al desactivar el usuario" do
    # 1. Sesión web abierta mientras recepción está activo
    reception_session = open_session
    reception_session.post login_path, params: { email: @reception_a.email, password: "password123" }
    reception_session.assert_redirected_to admin_root_path

    # Desactivar desde sesión de admin
    admin_session = open_session
    admin_session.post login_path, params: { email: @admin.email, password: "password123" }
    admin_session.patch deactivate_admin_user_path(@reception_a)
    admin_session.assert_redirected_to admin_users_path
    assert_not @reception_a.reload.active?

    # La sesión web previa ya no puede ejecutar operaciones protegidas
    reception_session.get admin_reservations_path(format: :json)
    reception_session.assert_response :unauthorized

    reception_session.patch admin_reservation_path(@partial_res), params: { reservation: { contact_name: "No Permitido" } }
    reception_session.assert_redirected_to login_path
    assert_nil @partial_res.reload.contact_name

    # 2. JWT emitido mientras el cliente estaba activo
    client_headers = api_headers(@client)
    get api_v1_reservations_url, headers: client_headers
    assert_response :ok

    admin_session.patch deactivate_admin_user_path(@client)
    admin_session.assert_redirected_to admin_users_path
    assert_not @client.reload.active?

    get api_v1_reservations_url, headers: client_headers
    assert_response :unauthorized

    assert_no_difference("Reservation.count") do
      post api_v1_reservations_url, headers: client_headers, params: {
        reservation: {
          court_id: @court_equal.id,
          reservation_date: 10.days.from_now.to_date,
          start_time: "15:00",
          end_time: "16:00"
        }
      }
    end
    assert_response :unauthorized

    admin_session.patch activate_admin_user_path(@client)
    admin_session.assert_redirected_to admin_users_path
    assert @client.reload.active?

    get api_v1_reservations_url, headers: client_headers
    assert_response :unauthorized

    new_headers = api_headers(@client)
    get api_v1_reservations_url, headers: new_headers
    assert_response :ok
  end

  test "reception y client no pueden activar ni desactivar usuarios y admin no puede darse de baja a si mismo" do
    inactive_client = User.create!(
      name: "Cliente Inactivo",
      email: "inactivo_perm@sportshub.com",
      password: "password123",
      role: :client,
      active: false
    )

    # Reception recibe 403
    login_web(@reception_a)
    patch deactivate_admin_user_path(@client)
    assert_response :forbidden
    assert @client.reload.active?

    patch activate_admin_user_path(inactive_client)
    assert_response :forbidden
    assert_not inactive_client.reload.active?

    # Client recibe 403
    delete logout_path
    client_user = User.create!(
      name: "Cliente Web",
      email: "cliente_web_perm@sportshub.com",
      password: "password123",
      role: :client
    )
    post login_path, params: { email: client_user.email, password: "password123" }
    assert_redirected_to login_path

    # Admin no puede darse de baja a sí mismo
    login_web(@admin)
    patch deactivate_admin_user_path(@admin)
    assert_redirected_to admin_users_path
    assert @admin.reload.active?
  end

  test "admin no puede cambiar rol ni desactivar a otro admin" do
    other_admin = User.create!(
      name: "Otro Admin",
      email: "otro_admin_integridad@sportshub.com",
      password: "password123",
      role: :admin
    )
    login_web(@admin)

    patch admin_user_path(other_admin), params: { user: { role: "reception", sports_complex_id: @complex_a.id } }
    assert_response :unprocessable_entity
    assert other_admin.reload.admin?

    patch deactivate_admin_user_path(other_admin)
    assert_redirected_to admin_users_path
    assert other_admin.reload.active?
  end

  test "usuario client autenticado recibe 403 al intentar activate y deactivate" do
    inactive_client = User.create!(
      name: "Cliente Inactivo Directo",
      email: "inactivo_directo@sportshub.com",
      password: "password123",
      role: :client,
      active: false
    )

    client_session = open_session
    client_session.post login_path, params: { email: @client.email, password: "password123" }
    client_session.assert_redirected_to login_path

    client_session.patch deactivate_admin_user_path(@reception_a)
    client_session.assert_response :forbidden
    assert @reception_a.reload.active?

    client_session.patch activate_admin_user_path(inactive_client)
    client_session.assert_response :forbidden
    assert_not inactive_client.reload.active?
  end

  test "no se puede eliminar fisicamente un usuario con reservas, pagos o auditoria asociados" do
    assert_not @client.destroy
    assert User.exists?(@client.id)
    assert Reservation.exists?(@paid_res.id)
    assert Payment.exists?(@paid_deposit.id)

    assert_not @reception_a.destroy
    assert User.exists?(@reception_a.id)
    assert Payment.exists?(@paid_deposit.id)
    assert_equal @reception_a.id, @paid_deposit.reload.collected_by_user_id
  end

  test "clientes inactivos no aparecen en el selector de nuevas reservas pero sus reservas historicas siguen accesibles" do
    inactive_client = User.create!(
      name: "Cliente Baja Selector",
      email: "baja_selector@sportshub.com",
      password: "password123",
      role: :client,
      active: false
    )
    historical_res = Reservation.create!(
      user: inactive_client,
      court: @court_equal,
      reservation_date: 9.days.from_now.to_date,
      start_time: "16:00",
      end_time: "17:00",
      status: :confirmed
    )

    login_web(@admin)
    get new_admin_reservation_path
    assert_response :ok
    assert_includes response.body, @client.name
    assert_not_includes response.body, inactive_client.name

    get admin_reservation_path(historical_res)
    assert_response :ok
    assert_includes response.body, inactive_client.name
  end

  test "Court protege reservas con y sin pagos al intentar eliminarse y permite borrar cancha vacia" do
    empty_court = Court.create!(
      name: "Cancha Vacia",
      sports_complex: @complex_a,
      sport: @sport,
      surface_type: "Polvo",
      base_price: 8000,
      is_active: true
    )
    court_legacy_only = Court.create!(
      name: "Cancha Legacy",
      sports_complex: @complex_a,
      sport: @sport,
      surface_type: "Polvo",
      base_price: 9000,
      is_active: true
    )
    legacy_res = Reservation.create!(
      user: @client,
      court: court_legacy_only,
      reservation_date: 11.days.from_now.to_date,
      start_time: "17:00",
      end_time: "18:00",
      status: :confirmed,
      payment_status: :partially_paid,
      deposit_amount: 2700,
      deposit_paid_at: 1.day.ago
    )

    login_web(@admin)

    # Cancha con reserva sin registros en payments (solo deposit_amount)
    assert_no_difference("Court.count") do
      assert_no_difference("Reservation.count") do
        delete admin_court_path(court_legacy_only)
      end
    end
    assert_redirected_to admin_courts_path
    assert Court.exists?(court_legacy_only.id)
    assert Reservation.exists?(legacy_res.id)

    # Cancha con reserva con registros en payments
    assert_no_difference("Court.count") do
      assert_no_difference("Payment.count") do
        delete admin_court_path(@court_high)
      end
    end
    assert_redirected_to admin_courts_path
    assert Court.exists?(@court_high.id)
    assert Reservation.exists?(@paid_res.id)
    assert Payment.exists?(@paid_deposit.id)

    # Cancha sin reservas sí se elimina
    assert_difference("Court.count", -1) do
      delete admin_court_path(empty_court)
    end
    assert_redirected_to admin_courts_path
    assert_not Court.exists?(empty_court.id)
  end
end
