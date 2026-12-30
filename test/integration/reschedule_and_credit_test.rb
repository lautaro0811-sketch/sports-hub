require "test_helper"
require "open3"
require "fileutils"
require "digest"

class RescheduleAndCreditTest < ActiveSupport::TestCase
  self.fixture_table_names = []
  self.use_transactional_tests = false

  setup do
    cleanup_test_data
    @sport = Sport.find_or_create_by!(name: "Pádel Reprogramación")
    @complex = SportsComplex.find_or_create_by!(name: "Complejo Reprogramación") do |complex|
      complex.address = "Calle 1"
      complex.city = "La Plata"
    end
    @exact_court = Court.find_or_create_by!(name: "Cancha Exacta") do |court|
      court.sports_complex = @complex
      court.sport = @sport
      court.surface_type = "Sintético"
      court.base_price = 30000
      court.is_active = true
    end
    @exact_court.update!(
      name: "Cancha Exacta",
      sports_complex: @complex,
      sport: @sport,
      surface_type: "Sintético",
      base_price: 30000,
      is_active: true
    )
    @different_court = Court.find_or_create_by!(name: "Cancha Distinta") do |court|
      court.sports_complex = @complex
      court.sport = @sport
      court.surface_type = "Sintético"
      court.base_price = 40000
      court.is_active = true
    end
    @different_court.update!(
      name: "Cancha Distinta",
      sports_complex: @complex,
      sport: @sport,
      surface_type: "Sintético",
      base_price: 40000,
      is_active: true
    )
    @client = User.find_or_create_by!(email: "cliente_credito@sportshub.com") do |user|
      user.name = "Cliente Crédito"
      user.password = "password123"
      user.role = :client
    end
    @client.update!(
      name: "Cliente Crédito",
      email: "cliente_credito@sportshub.com",
      password: "password123",
      role: :client
    )
    @other_client = User.find_or_create_by!(email: "otro_cliente_credito@sportshub.com") do |user|
      user.name = "Otro Cliente Crédito"
      user.password = "password123"
      user.role = :client
    end
    @other_client.update!(
      name: "Otro Cliente Crédito",
      password: "password123",
      role: :client
    )
    @reception = User.find_or_create_by!(email: "recepcion_credito@sportshub.com") do |user|
      user.name = "Recepción Crédito"
      user.password = "password123"
      user.role = :reception
      user.sports_complex = @complex
    end
    @reception.update!(
      name: "Recepción Crédito",
      email: "recepcion_credito@sportshub.com",
      password: "password123",
      role: :reception,
      sports_complex: @complex
    )
    @origin = create_paid_reservation
  end

  teardown do
    cleanup_test_data
  end

  test "reprogramacion crea credito usado, nueva sena y reserva nueva pagada" do
    result = reschedule(@origin)

    assert result.success?
    destination = result.reservation
    credit = result.credit
    assert destination.paid?
    assert_equal 30000.0, destination.total_price.to_f
    assert_equal 10000.0, destination.deposit_amount.to_f
    assert_equal 30000.0, destination.total_paid_amount.to_f
    assert_equal 20000.0, destination.applied_credit_amount.to_f
    assert_equal 0.0, destination.remaining_balance.to_f
    assert_equal @origin.id, destination.reprogrammed_from_reservation_id
    assert_equal @client.id, destination.user_id
    assert_equal 1, destination.payments.where(kind: :deposit).count
    assert_equal 10000.0, destination.payments.where(kind: :deposit).sum(:amount).to_f

    assert @origin.reload.cancelled?
    assert @origin.paid?
    assert_equal 2, @origin.payments.count
    assert_equal 10000.0, @origin.payments.where(kind: :deposit).sum(:amount).to_f
    assert_equal 20000.0, @origin.payments.where(kind: :remaining_balance).sum(:amount).to_f

    assert credit.used?
    assert_equal 20000.0, credit.amount.to_f
    assert_equal @client.id, credit.user_id
    assert_equal @origin.id, credit.origin_reservation_id
    assert_equal destination.id, credit.destination_reservation_id
    assert_not_nil credit.used_at
    assert_equal @reception.id, credit.used_by_user_id
    assert_equal credit.id, @origin.reload.origin_credit.id
    assert_equal credit.id, destination.reload.destination_credit.id
  end

  test "rechaza franja de distinto valor y no cancela la reserva original" do
    result = reschedule(@origin, court: @different_court)

    assert_not result.success?
    assert_includes result.error, "exactamente el mismo valor"
    assert_not @origin.reload.cancelled?
    assert_nil @origin.origin_credit
    assert_equal 0, ReservationCredit.count
  end

  test "rechaza cliente destino distinto y credito de otro cliente" do
    result = reschedule(@origin, target_user_id: @other_client.id)

    assert_not result.success?
    assert_includes result.error, "propietario"
    assert_not @origin.reload.cancelled?
    assert_nil @origin.origin_credit
  end

  test "segunda reprogramacion de la misma reserva original rechaza uso duplicado" do
    first = reschedule(@origin)
    assert first.success?

    second = reschedule(@origin.reload)
    assert_not second.success?
    assert_includes second.error, "ya generó crédito"
    assert_equal 1, ReservationCredit.count
  end

  test "nueva sena es obligatoria" do
    result = reschedule(@origin, payment_method: nil)

    assert_not result.success?
    assert_includes result.error, "medio de pago"
    assert_not @origin.reload.cancelled?
    assert_nil @origin.origin_credit
    assert_equal 0, Payment.where(reservation_id: Reservation.where(reprogrammed_from_reservation_id: @origin.id)).count
  end

  test "fallo de solapamiento revierte toda la transaccion" do
    overlap_date = 7.days.from_now.to_date
    Reservation.create!(
      user: @client,
      court: @exact_court,
      reservation_date: overlap_date,
      start_time: "18:00",
      end_time: "19:00",
      status: :confirmed
    )

    result = reschedule(@origin, reservation_date: overlap_date)

    assert_not result.success?
    assert_includes result.error, "ya se encuentra reservada"
    assert_not @origin.reload.cancelled?
    assert_nil @origin.origin_credit
    assert_equal 0, ReservationCredit.count
    assert_equal 0, Reservation.where(reprogrammed_from_reservation_id: @origin.id).count
  end

  test "cancelacion normal pagada se rechaza y parcial conserva seña sin credito" do
    paid_result = Reservations::CancelService.new(
      reservation: @origin,
      actor: @reception
    ).call
    assert_not paid_result.success?
    assert_includes paid_result.error, "reprogramación"
    assert_not @origin.reload.cancelled?

    partial = Reservation.create!(
      user: @client,
      court: @exact_court,
      reservation_date: 8.days.from_now.to_date,
      start_time: "10:00",
      end_time: "11:00",
      status: :confirmed,
      payment_status: :partially_paid,
      deposit_amount: 9000,
      deposit_paid_at: 1.hour.ago
    )
    partial_deposit = Payment.create!(
      reservation: partial,
      collected_by_user: @reception,
      amount: 9000,
      kind: :deposit,
      payment_method: :efectivo,
      paid_at: 1.hour.ago
    )

    partial_result = Reservations::CancelService.new(
      reservation: partial,
      actor: @reception
    ).call
    assert partial_result.success?
    assert partial.reload.cancelled?
    assert partial.partially_paid?
    assert_equal 9000.0, partial_deposit.reload.amount.to_f
    assert_nil partial.origin_credit
    assert_equal 0, ReservationCredit.count
  end

  test "dos reprogramaciones concurrentes generan un unico credito" do
    ready = Queue.new
    go = Queue.new
    results = Queue.new

    threads = 2.times.map do
      Thread.new do
        ready << true
        go.pop
        origin = Reservation.find(@origin.id)
        results << reschedule(origin)
      end
    end

    2.times { ready.pop }
    2.times { go << true }
    threads.each(&:join)
    outcomes = 2.times.map { results.pop }

    assert_equal 1, outcomes.count(&:success?)
    assert_equal 1, outcomes.count { |result| !result.success? }
    assert_equal 1, ReservationCredit.count
    assert @origin.reload.cancelled?
  end

  test "concurrencia cobro/cancelacion parcial conserva estado economico coherente" do
    script = <<~'RUBY'
      user = User.find_or_create_by!(email: "concurrency_collect_cancel@sportshub.com") do |record|
        record.name = "Concurrency Collect Cancel"
        record.password = "password123"
        record.role = :client
      end
      complex = SportsComplex.find_or_create_by!(name: "Concurrency Collect Cancel Complex") do |record|
        record.address = "Calle 1"
        record.city = "La Plata"
      end
      sport = Sport.find_or_create_by!(name: "Concurrency Collect Cancel Sport")
      court = Court.find_or_create_by!(name: "Concurrency Collect Cancel Court") do |record|
        record.sports_complex = complex
        record.sport = sport
        record.surface_type = "Sintético"
        record.base_price = 30000
        record.is_active = true
      end
      reception = User.find_or_create_by!(email: "concurrency_collect_cancel_reception@sportshub.com") do |record|
        record.name = "Concurrency Reception"
        record.password = "password123"
        record.role = :reception
        record.sports_complex = complex
      end
      partial = Reservation.create!(
        user: user,
        court: court,
        reservation_date: 10.days.from_now.to_date,
        start_time: "10:00",
        end_time: "11:00",
        status: :confirmed,
        payment_status: :partially_paid,
        deposit_amount: 9000,
        deposit_paid_at: 1.hour.ago
      )
      Payment.create!(
        reservation: partial,
        collected_by_user: reception,
        amount: 9000,
        kind: :deposit,
        payment_method: :efectivo,
        paid_at: 1.hour.ago
      )
      ready = Queue.new
      go = Queue.new
      results = Queue.new
      threads = [
        Thread.new do
          ready << true
          go.pop
          results << Reservations::CollectRemainingService.new(
            reservation: Reservation.find(partial.id),
            actor: reception,
            payment_method: :efectivo
          ).call
        end,
        Thread.new do
          ready << true
          go.pop
          results << Reservations::CancelService.new(
            reservation: Reservation.find(partial.id),
            actor: reception
          ).call
        end
      ]
      2.times { ready.pop }
      2.times { go << true }
      threads.each(&:join)
      outcomes = 2.times.map { results.pop }
      partial.reload
      coherent = if partial.cancelled?
                   partial.partially_paid? && partial.payments.count == 1
                 else
                   partial.paid? && partial.payments.count == 2
                 end
      puts "SUCCESS_ONE=#{outcomes.count(&:success?) == 1}"
        puts "FINAL_COHERENT=#{coherent}"
    RUBY

    database_path = Rails.root.join("storage/concurrency_collect_cancel.sqlite3")
    File.delete(database_path) if File.exist?(database_path)
    env = {
      "DATABASE_URL" => "sqlite3:storage/concurrency_collect_cancel.sqlite3",
      "RAILS_ENV" => "test"
    }
    schema_stdout, schema_status = Open3.capture2e(env, Rails.root.join("bin/rails").to_s, "db:schema:load")
    assert schema_status.success?, schema_stdout

    stdout, status = Open3.capture2e(
      env,
      Rails.root.join("bin/rails").to_s,
      "runner",
      "-e",
      "test",
      script
    )

    assert status.success?, stdout
    assert_includes stdout, "SUCCESS_ONE=true"
    assert_includes stdout, "FINAL_COHERENT=true"
  ensure
    File.delete(database_path) if database_path && File.exist?(database_path)
  end

  private

  def cleanup_test_data
    assert_payment_triggers
    reset_database_from_template
    assert_payment_triggers
  end

  def reset_database_from_template
    template_path = payment_template_path
    ensure_payment_template(template_path)

    current_database = ActiveRecord::Base.connection_db_config.database
    current_database = Rails.root.join(current_database).to_s unless Pathname.new(current_database).absolute?
    ActiveRecord::Base.connection_pool.disconnect!
    FileUtils.cp(template_path, current_database)
    ActiveRecord::Base.establish_connection
  end

  def ensure_payment_template(template_path)
    return if File.exist?(template_path) && payment_triggers(template_path).sort == payment_trigger_names.sort

    File.delete(template_path) if File.exist?(template_path)
    env = {
      "DATABASE_URL" => "sqlite3:#{template_path}",
      "RAILS_ENV" => "test"
    }
    stdout, status = Open3.capture2e(env, Rails.root.join("bin/rails").to_s, "db:schema:load")
    assert status.success?, stdout
    assert_equal payment_trigger_names.sort, payment_triggers(template_path).sort
  end

  def payment_template_path
    current_database = ActiveRecord::Base.connection_db_config.database
    basename = File.basename(current_database)
    worker_suffix = basename[/_(\d+)$/, 1]
    schema_hash = Digest::SHA256.file(Rails.root.join("db/schema.rb")).hexdigest[0, 12]
    suffix = worker_suffix ? "_#{worker_suffix}" : ""
    Rails.root.join("storage", "reschedule_credit_template#{suffix}_#{schema_hash}.sqlite3").to_s
  end

  def assert_payment_triggers
    assert_equal payment_trigger_names.sort, payment_triggers(nil).sort
  end

  def payment_triggers(database_path)
    if database_path
      connection = SQLite3::Database.new(database_path)
      connection.execute(<<~SQL).map { |row| row[0] }
        SELECT name
        FROM sqlite_master
        WHERE type = 'trigger'
          AND tbl_name = 'payments'
        ORDER BY name
      SQL
    else
      ActiveRecord::Base.connection.select_values(<<~SQL)
        SELECT name
        FROM sqlite_master
        WHERE type = 'trigger'
          AND tbl_name = 'payments'
        ORDER BY name
      SQL
    end
  ensure
    connection.close if database_path && connection
  end

  def payment_trigger_names
    %w[payments_immutable_update payments_immutable_delete]
  end

  def create_paid_reservation
    reservation = Reservation.create!(
      user: @client,
      court: @exact_court,
      reservation_date: 4.days.from_now.to_date,
      start_time: "18:00",
      end_time: "19:00",
      status: :confirmed,
      payment_status: :paid,
      deposit_amount: 10000,
      deposit_paid_at: 2.hours.ago
    )
    Payment.create!(
      reservation: reservation,
      collected_by_user: @reception,
      amount: 10000,
      kind: :deposit,
      payment_method: :mercado_pago,
      paid_at: 2.hours.ago
    )
    Payment.create!(
      reservation: reservation,
      collected_by_user: @reception,
      amount: 20000,
      kind: :remaining_balance,
      payment_method: :efectivo,
      paid_at: 1.hour.ago
    )
    reservation
  end

  def reschedule(origin, court: @exact_court, reservation_date: 7.days.from_now.to_date,
                 target_user_id: nil, payment_method: :efectivo)
    Reservations::RescheduleService.new(
      origin: origin,
      actor: @reception,
      court_id: court.id,
      reservation_date: reservation_date,
      start_time: "18:00",
      end_time: "19:00",
      target_user_id: target_user_id,
      payment_method: payment_method
    ).call
  end
end
