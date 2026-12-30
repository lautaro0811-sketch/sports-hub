require "test_helper"

class RolesAndPermissionsTest < ActionDispatch::IntegrationTest
  fixtures []
  self.fixture_table_names = []

  setup do
    travel_to Time.zone.local(2026, 12, 29, 12, 0, 0)

    @sport = Sport.find_or_create_by!(name: "Fútbol Permisos")

    @complex_a = SportsComplex.create!(name: "Complejo A", address: "Calle A 1", city: "La Plata")
    @complex_b = SportsComplex.create!(name: "Complejo B", address: "Calle B 2", city: "Gonnet")

    @court_a = Court.create!(
      name: "Cancha A1",
      sports_complex: @complex_a,
      sport: @sport,
      surface_type: "Sintético",
      base_price: 20000,
      is_active: true
    )

    @court_b = Court.create!(
      name: "Cancha B1",
      sports_complex: @complex_b,
      sport: @sport,
      surface_type: "Sintético",
      base_price: 25000,
      is_active: true
    )

    @pricing_scheme = PricingScheme.create!(name: "Tarifa Base Permisos")

    @admin = User.create!(
      name: "Admin Permisos",
      email: "admin_perm@sportshub.com",
      password: "password123",
      role: :admin
    )

    @reception_a = User.create!(
      name: "Recepcion A",
      email: "recepcion_a@sportshub.com",
      password: "password123",
      role: :reception,
      sports_complex: @complex_a
    )

    @client = User.create!(
      name: "Cliente Permisos",
      email: "cliente_perm@sportshub.com",
      password: "password123",
      role: :client
    )

    @other_client = User.create!(
      name: "Otro Cliente Permisos",
      email: "otro_cliente_perm@sportshub.com",
      password: "password123",
      role: :client
    )

    @res_a = Reservation.create!(
      user: @client,
      court: @court_a,
      reservation_date: 3.days.from_now.to_date,
      start_time: "18:00",
      end_time: "19:00",
      status: :confirmed,
      payment_status: :partially_paid,
      deposit_amount: 6000,
      deposit_paid_at: 1.hour.ago
    )

    @res_b = Reservation.create!(
      user: @client,
      court: @court_b,
      reservation_date: 3.days.from_now.to_date,
      start_time: "18:00",
      end_time: "19:00",
      status: :confirmed,
      payment_status: :partially_paid,
      deposit_amount: 7500,
      deposit_paid_at: 1.hour.ago
    )

    soon = 6.hours.from_now
    @res_a_soon = Reservation.create!(
      user: @client,
      court: @court_a,
      reservation_date: soon.to_date,
      start_time: soon.strftime("%H:%M"),
      end_time: (soon + 1.hour).strftime("%H:%M"),
      status: :confirmed,
      payment_status: :unpaid
    )
  end

  def login_web(user)
    post login_path, params: { email: user.email, password: "password123" }
  end

  def api_headers(user)
    token = JsonWebToken.encode(user_id: user.id)
    { "Authorization" => "Bearer #{token}", "Accept" => "application/json" }
  end

  # ── Admin ──

  test "admin accede a reservas de distintos complejos y gestiona configuracion y usuarios" do
    login_web(@admin)
    assert_redirected_to admin_root_path

    get admin_reservations_path(format: :json)
    assert_response :ok
    ids = response.parsed_body["reservations"].map { |r| r["id"] }
    assert_includes ids, @res_a.id
    assert_includes ids, @res_b.id

    get admin_sports_complexes_path
    assert_response :ok

    get admin_pricing_schemes_path
    assert_response :ok

    get admin_users_path
    assert_response :ok

    assert_difference("User.count", 1) do
      post admin_users_path, params: {
        user: {
          name: "Recepcion B",
          email: "recepcion_b@sportshub.com",
          role: "reception",
          sports_complex_id: @complex_b.id,
          password: "password123",
          password_confirmation: "password123"
        }
      }
    end
    assert_redirected_to admin_users_path
    created = User.find_by!(email: "recepcion_b@sportshub.com")
    assert created.reception?
    assert_equal @complex_b.id, created.sports_complex_id
  end

  test "admin no puede quitarse su propio rol de administrador" do
    login_web(@admin)
    patch admin_user_path(@admin), params: { user: { role: "reception", sports_complex_id: @complex_a.id } }
    assert_response :unprocessable_entity
    assert @admin.reload.admin?
  end

  test "admin puede cancelar fuera de plazo solo con override y motivo" do
    login_web(@admin)

    patch cancel_admin_reservation_path(@res_a_soon), params: { format: :json }
    assert_response :unprocessable_entity
    assert_not @res_a_soon.reload.cancelled?

    patch cancel_admin_reservation_path(@res_a_soon), params: {
      override_deadline: true,
      cancellation_reason: "Mantenimiento de emergencia",
      format: :json
    }
    assert_response :ok
    @res_a_soon.reload
    assert @res_a_soon.cancelled?
    assert_equal @admin.id, @res_a_soon.cancelled_by_user_id
    assert @res_a_soon.cancellation_deadline_override?
    assert_equal "Mantenimiento de emergencia", @res_a_soon.cancellation_reason
  end

  # ── Reception ──

  test "reception solo ve reservas de su complejo e importes individuales en JSON" do
    login_web(@reception_a)
    assert_redirected_to admin_root_path

    get admin_reservations_path(format: :json)
    assert_response :ok
    reservations = response.parsed_body["reservations"]
    ids = reservations.map { |r| r["id"] }
    assert_includes ids, @res_a.id
    assert_not_includes ids, @res_b.id

    res_a_json = reservations.find { |r| r["id"] == @res_a.id }
    assert_equal 20000.0, res_a_json["total_price"]
    assert_equal 6000.0, res_a_json["deposit_amount"]
    assert_equal 14000.0, res_a_json["remaining_balance"]
    assert_equal 14000.0, res_a_json["pending_balance"]
  end

  test "reception recibe 403 al filtrar por otro complejo y 404 ante IDs ajenos" do
    login_web(@reception_a)

    get admin_root_path(complex_id: @complex_b.id)
    assert_response :forbidden

    get admin_reservations_path(sports_complex_id: @complex_b.id, format: :json)
    assert_response :forbidden

    get admin_reservation_path(@res_b, format: :json)
    assert_response :not_found

    patch admin_reservation_path(@res_b), params: { reservation: { contact_name: "Hack" } }
    assert_response :not_found

    patch cancel_admin_reservation_path(@res_b, format: :json)
    assert_response :not_found
    assert_not @res_b.reload.cancelled?

    patch collect_remaining_admin_reservation_path(@res_b, format: :json), params: { payment_method: "efectivo" }
    assert_response :not_found
    assert @res_b.reload.partially_paid?

    get admin_court_time_slots_path(@court_b)
    assert_response :not_found
  end

  test "reception recibe 404 al crear o reasignar reserva a cancha de otro complejo" do
    login_web(@reception_a)

    assert_no_difference("Reservation.count") do
      post admin_reservations_path, params: {
        reservation: {
          court_id: @court_b.id,
          contact_name: "Walk In",
          reservation_date: 4.days.from_now.to_date,
          start_time: "15:00",
          end_time: "16:00"
        }
      }
    end
    assert_response :not_found

    patch admin_reservation_path(@res_a), params: { reservation: { court_id: @court_b.id } }
    assert_response :not_found
    assert_equal @court_a.id, @res_a.reload.court_id
  end

  test "reception puede crear, modificar, cobrar y cancelar reservas de su complejo con trazabilidad" do
    login_web(@reception_a)

    assert_difference("Reservation.count", 1) do
      post admin_reservations_path, params: {
        reservation: {
          court_id: @court_a.id,
          contact_name: "Juan Walk-in",
          contact_phone: "2215550000",
          reservation_date: 4.days.from_now.to_date,
          start_time: "15:00",
          end_time: "16:00",
          status: "confirmed"
        }
      }
    end
    created = Reservation.order(:id).last
    assert_equal @reception_a.id, created.created_by_user_id

    patch admin_reservation_path(created), params: { reservation: { contact_name: "Juan Editado" } }
    assert_redirected_to admin_reservation_path(created)
    created.reload
    assert_equal "Juan Editado", created.contact_name
    assert_equal @reception_a.id, created.updated_by_user_id

    patch collect_remaining_admin_reservation_path(@res_a, format: :json), params: { payment_method: "efectivo" }
    assert_response :ok
    assert @res_a.reload.paid?
    payment = @res_a.payments.last
    assert_equal @reception_a.id, payment.collected_by_user_id
    assert_equal 14000.0, payment.amount.to_f
    assert_not_nil payment.paid_at
  end

  test "reception puede cancelar reservas de su complejo dentro de las 24 horas sin override ni motivo" do
    login_web(@reception_a)

    patch cancel_admin_reservation_path(@res_a_soon, format: :json)
    assert_response :ok
    @res_a_soon.reload
    assert @res_a_soon.cancelled?
    assert_equal @reception_a.id, @res_a_soon.cancelled_by_user_id
    assert_not_nil @res_a_soon.cancelled_at
    assert @res_a_soon.cancellation_deadline_override?
  end

  test "reception recibe 403 en configuracion de complejos, canchas, precios, turnos y usuarios" do
    login_web(@reception_a)

    get admin_sports_complexes_path
    assert_response :forbidden

    get new_admin_court_path
    assert_response :forbidden

    patch admin_court_path(@court_a), params: { court: { base_price: 1 } }
    assert_response :forbidden
    assert_equal 20000, @court_a.reload.base_price.to_i

    get admin_pricing_schemes_path
    assert_response :forbidden

    post admin_court_time_slots_path(@court_a), params: { days_of_week: [ 1 ], start_time: "10:00", end_time: "11:00" }
    assert_response :forbidden

    get admin_users_path
    assert_response :forbidden

    patch admin_user_path(@reception_a), params: { user: { sports_complex_id: @complex_b.id } }
    assert_response :forbidden
    assert_equal @complex_a.id, @reception_a.reload.sports_complex_id
  end

  test "reception sin complejo asignado recibe 403 y no puede operar" do
    orphan_reception = User.new(
      name: "Recepcion Sin Complejo",
      email: "orphan_rec@sportshub.com",
      password: "password123",
      role: :reception,
      sports_complex_id: nil
    )
    orphan_reception.save!(validate: false)

    login_web(orphan_reception)
    assert_redirected_to admin_root_path

    get admin_root_path
    assert_response :forbidden

    get admin_reservations_path(format: :json)
    assert_response :forbidden
  end

  # ── Client ──

  test "client no puede acceder al backoffice" do
    post login_path, params: { email: @client.email, password: "password123" }
    assert_redirected_to login_path

    get admin_root_path
    assert_response :forbidden
  end

  test "client no puede eludir restriccion de 24 horas enviando parametros falsos" do
    delete api_v1_reservation_url(@res_a_soon),
           params: { override_deadline: true, role: "reception", cancellation_reason: "urgente" },
           headers: api_headers(@client)

    assert_response :unprocessable_entity
    assert_not @res_a_soon.reload.cancelled?
  end

  test "registro por API ignora role y sports_complex_id enviados por cliente" do
    post api_v1_auth_register_url, params: {
      name: "Attacker",
      email: "attacker@sportshub.com",
      password: "password123",
      password_confirmation: "password123",
      role: "admin",
      sports_complex_id: @complex_a.id
    }

    assert_response :created
    created = User.find_by!(email: "attacker@sportshub.com")
    assert created.client?
    assert_nil created.sports_complex_id
  end

  # ── Validaciones de rol ──

  test "usuario de recepcion requiere complejo asignado y no admite rol nulo" do
    user = User.new(name: "Rec", email: "rec_invalid@sportshub.com", password: "password123", role: :reception)
    assert_not user.valid?
    assert user.errors[:sports_complex].any?

    nil_role_user = User.new(name: "Nil", email: "nil_role@sportshub.com", password: "password123", role: nil)
    assert_not nil_role_user.valid?
    assert nil_role_user.errors[:role].any?
  end

  test "listado HTML de reservas renderiza correctamente walk-in con y sin telefono" do
    Reservation.create!(
      court: @court_a,
      contact_name: "Walk In Con Tel",
      contact_phone: "2215551111",
      reservation_date: 5.days.from_now.to_date,
      start_time: "14:00",
      end_time: "15:00",
      status: :confirmed
    )
    Reservation.create!(
      court: @court_a,
      contact_name: "Walk In Sin Tel",
      reservation_date: 5.days.from_now.to_date,
      start_time: "15:00",
      end_time: "16:00",
      status: :pending
    )

    login_web(@reception_a)
    get admin_reservations_path
    assert_response :ok
    assert_includes response.body, "Walk In Con Tel"
    assert_includes response.body, "2215551111"
    assert_includes response.body, "Walk In Sin Tel"
    assert_includes response.body, @client.name
    assert_not_includes response.body, "Todos los complejos"
  end

  test "reception no ve botones de crear, editar o eliminar en listado de canchas" do
    login_web(@reception_a)
    get admin_courts_path
    assert_response :ok
    assert_includes response.body, @court_a.name
    assert_not_includes response.body, @court_b.name
    assert_not_includes response.body, "Nueva Cancha"
    assert_not_includes response.body, "Editar"
    assert_not_includes response.body, "Eliminar"
    assert_not_includes response.body, "Todos los complejos"
  end

  test "reception puede modificar reserva de su complejo dentro de las 24 horas" do
    login_web(@reception_a)
    patch admin_reservation_path(@res_a_soon), params: { reservation: { contact_name: "Actualizado <24h" } }
    assert_redirected_to admin_reservation_path(@res_a_soon)
    @res_a_soon.reload
    assert_equal "Actualizado <24h", @res_a_soon.contact_name
    assert_equal @reception_a.id, @res_a_soon.updated_by_user_id
  end

  test "JSON de reception omite payments y JSON de admin incluye payments" do
    Payment.create!(
      reservation: @res_a,
      collected_by_user: @admin,
      amount: 6000,
      kind: :deposit,
      payment_method: :mercado_pago,
      paid_at: Time.current
    )

    login_web(@reception_a)
    get admin_reservation_path(@res_a, format: :json)
    assert_response :ok
    assert_nil response.parsed_body["payments"]
    assert_equal 20000.0, response.parsed_body["total_price"]

    delete logout_path
    login_web(@admin)
    get admin_reservation_path(@res_a, format: :json)
    assert_response :ok
    assert_kind_of Array, response.parsed_body["payments"]
    assert_equal 1, response.parsed_body["payments"].size
    assert_equal 6000.0, response.parsed_body["payments"].first["amount"]
  end

  test "reception no puede inyectar total_price, deposit_amount ni payment_status" do
    login_web(@reception_a)

    post admin_reservations_path, params: {
      reservation: {
        court_id: @court_a.id,
        contact_name: "Inyeccion Create",
        reservation_date: 6.days.from_now.to_date,
        start_time: "10:00",
        end_time: "11:00",
        total_price: 1,
        deposit_amount: 1,
        payment_status: "paid"
      }
    }
    created = Reservation.order(:id).last
    assert_equal 20000.0, created.total_price.to_f
    assert_nil created.deposit_amount
    assert created.unpaid?

    patch admin_reservation_path(@res_a), params: {
      reservation: {
        total_price: 1,
        deposit_amount: 1,
        payment_status: "paid"
      }
    }
    @res_a.reload
    assert_equal 20000.0, @res_a.total_price.to_f
    assert_equal 6000.0, @res_a.deposit_amount.to_f
    assert @res_a.partially_paid?
  end

  test "admin recibe 422 al enviar rol invalido en create y update de usuario" do
    login_web(@admin)

    assert_no_difference("User.count") do
      post admin_users_path, params: {
        user: {
          name: "Rol Invalido",
          email: "rol_invalido@sportshub.com",
          role: "superadmin",
          password: "password123",
          password_confirmation: "password123"
        }
      }
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "no es un rol válido"

    patch admin_user_path(@client), params: { user: { role: "superadmin", name: "No Debe Cambiar" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "no es un rol válido"
    @client.reload
    assert @client.client?
    assert_equal "Cliente Permisos", @client.name
  end

  test "admin y reception reciben 403 en endpoints API exclusivos de client" do
    [ @admin, @reception_a ].each do |staff|
      headers = api_headers(staff)

      get api_v1_reservations_url, headers: headers
      assert_response :forbidden

      post api_v1_reservations_url, headers: headers, params: {
        reservation: {
          court_id: @court_a.id,
          reservation_date: 8.days.from_now.to_date,
          start_time: "16:00",
          end_time: "17:00"
        }
      }
      assert_response :forbidden

      post api_v1_deposits_url, headers: headers, params: { reservation_id: @res_a.id }
      assert_response :forbidden

      post simulate_api_v1_deposits_url, headers: headers, params: { reservation_id: @res_a.id }
      assert_response :forbidden
    end
  end

  test "modificaciones concurrentes de horarios no permiten superposicion" do
    first = Reservation.create!(
      user: @client,
      court: @court_a,
      reservation_date: 9.days.from_now.to_date,
      start_time: "20:00",
      end_time: "21:00",
      status: :confirmed
    )
    second = Reservation.create!(
      user: @client,
      court: @court_a,
      reservation_date: 9.days.from_now.to_date,
      start_time: "22:00",
      end_time: "23:00",
      status: :confirmed
    )
    ready = Queue.new
    go = Queue.new
    statuses = Queue.new

    [ first, second ].each do |reservation|
      Thread.new do
        session = ActionDispatch::Integration::Session.new(Rails.application)
        session.post(login_path, params: { email: @admin.email, password: "password123" })
        ready << true
        go.pop
        session.patch("/admin/reservations/#{reservation.id}",
                      params: { reservation: { start_time: "19:00", end_time: "20:00" } })
        statuses << session.response.status
      end
    end

    2.times { ready.pop }
    2.times { go << true }
    statuses2 = 2.times.map { statuses.pop }

    assert_equal [ 302, 422 ], statuses2.sort
    assert_equal 1, Reservation.where(court_id: @court_a.id, reservation_date: 9.days.from_now.to_date)
                                .where(start_time: "19:00", end_time: "20:00")
                                .where.not(status: :cancelled)
                                .count
  end

  test "login rota la sesion mediante reset_session" do
    get login_path
    old_session_id = session.id

    login_web(@admin)
    assert_redirected_to admin_root_path
    assert_not_equal old_session_id, session.id
  end
end
