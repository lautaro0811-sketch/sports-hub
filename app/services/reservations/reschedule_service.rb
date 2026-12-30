module Reservations
  class RescheduleService
    Result = Struct.new(:success?, :reservation, :credit, :error, :status, keyword_init: true)

    def initialize(origin:, actor:, court_id:, reservation_date:, start_time:, end_time:,
                   target_user_id: nil, payment_method:, notes: nil)
      @origin = origin
      @actor = actor
      @court_id = court_id
      @reservation_date = reservation_date
      @start_time = start_time
      @end_time = end_time
      @target_user_id = target_user_id
      @payment_method = payment_method.to_s
      @notes = notes
    end

    def call
      return forbidden("Acceso denegado: no tenés permisos para reprogramar reservas.") unless @actor&.staff?
      return forbidden("Acceso denegado: la reserva pertenece a otro complejo.") unless @actor.can_access_complex?(@origin.court.sports_complex_id)
      return invalid("La reserva original debe estar completamente pagada.") unless @origin.paid?
      return invalid("La reserva original no pertenece a un cliente.") unless @origin.user&.client?
      return invalid("La reserva original ya generó crédito.") if @origin.association(:origin_credit).reload.present?
      return invalid("La reserva original se encuentra cancelada.") if @origin.cancelled?
      return invalid("El cliente destino no coincide con el propietario de la reserva.") if @target_user_id.present? && @target_user_id.to_s != @origin.user_id.to_s
      return invalid("Debés seleccionar un medio de pago válido.") unless Payment.payment_methods.key?(@payment_method)

      credit_amount = @origin.total_paid_amount - @origin.recorded_deposit_amount
      return invalid("No existe importe restante pagado para transformar en crédito.") unless credit_amount > 0

      court = Court.find_by(id: @court_id)
      return not_found("Cancha no encontrada.") unless court
      return not_found("Cancha no encontrada.") unless @actor.can_access_complex?(court.sports_complex_id)

      destination = nil
      credit = nil
      cancelled = false
      Reservations::ConcurrencyRetry.with_retry do
        Reservations::ImmediateTransaction.with_immediate do
          @origin.reload
          return invalid("La reserva original ya generó crédito.") if @origin.association(:origin_credit).reload.present?
          return invalid("La reserva original ya se encuentra cancelada.") if @origin.cancelled?

          destination = Reservation.new(
            user: @origin.user,
            court: court,
            reservation_date: @reservation_date,
            start_time: @start_time,
            end_time: @end_time,
            status: :confirmed,
            payment_status: :paid,
            created_by_user: @actor,
            reprogrammed_from_reservation: @origin
          )
          destination.recalculate_total_price!
          return invalid("El nuevo turno debe tener exactamente el mismo valor que la reserva original.") unless destination.total_price.to_d == @origin.total_price.to_d

          deposit = @origin.recorded_deposit_amount
          destination.deposit_amount = deposit
          destination.deposit_paid_at = Time.current
          destination.save!

          Payment.create!(
            reservation: destination,
            collected_by_user: @actor,
            amount: deposit,
            kind: :deposit,
            payment_method: @payment_method,
            paid_at: Time.current,
            notes: @notes.presence || "Seña obligatoria de reserva reprogramada"
          )

          credit = ReservationCredit.create!(
            user: @origin.user,
            origin_reservation: @origin,
            amount: credit_amount,
            status: :available,
            generated_at: Time.current,
            generated_by_user: @actor
          )
          credit.update!(
            status: :used,
            destination_reservation: destination,
            used_at: Time.current,
            used_by_user: @actor
          )

          if @origin.cancel!(
            cancelled_by: @actor,
            reason: "Reprogramación",
            allow_override: true,
            require_reason: false,
            allow_paid_reschedule: true
          )
            cancelled = true
          else
            raise ActiveRecord::Rollback
          end
        end
      end

      return invalid("La reserva original no pudo cancelarse.") unless cancelled

      Result.new(success?: true, reservation: destination, credit: credit, status: :ok)
    rescue ActiveRecord::RecordInvalid => e
      invalid(e.record.errors.full_messages.join(", "))
    rescue ActiveRecord::RecordNotUnique
      invalid("La reserva original ya generó crédito.")
    rescue Reservations::ConcurrencyConflict
      invalid("La reprogramación no pudo completarse por concurrencia. Intentá nuevamente.")
    rescue ActiveRecord::StatementInvalid => e
      overlap = Reservations::OverlapConflict.from_statement(e)
      raise unless overlap

      invalid(overlap.message)
    end

    private

    def invalid(message)
      Result.new(success?: false, error: message, status: :unprocessable_entity)
    end

    def forbidden(message)
      Result.new(success?: false, error: message, status: :forbidden)
    end

    def not_found(message)
      Result.new(success?: false, error: message, status: :not_found)
    end
  end
end
