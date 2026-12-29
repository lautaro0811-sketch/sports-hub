module Reservations
  class CollectRemainingService
    Result = Struct.new(:success?, :reservation, :payment, :error, :status, keyword_init: true)

    def initialize(reservation:, actor:, payment_method:, notes: nil)
      @reservation = reservation
      @actor = actor
      @payment_method = payment_method.to_s
      @notes = notes
    end

    def call
      unless @actor&.staff?
        return Result.new(success?: false, error: "Acceso denegado: no tenés permisos para registrar cobros.", status: :forbidden)
      end

      unless @actor.can_access_complex?(@reservation.court.sports_complex_id)
        return Result.new(success?: false, error: "Acceso denegado: la reserva pertenece a otro complejo.", status: :forbidden)
      end

      unless Payment.payment_methods.key?(@payment_method)
        return Result.new(success?: false, error: "Debés seleccionar un medio de pago válido.", status: :unprocessable_entity)
      end

      payment = nil
      @reservation.with_lock do
        if @reservation.cancelled?
          return Result.new(success?: false, error: "No se puede cobrar una reserva cancelada.", status: :unprocessable_entity)
        end

        if @reservation.paid?
          return Result.new(success?: false, error: "La reserva ya se encuentra pagada en su totalidad.", status: :unprocessable_entity)
        end

        unless @reservation.partially_paid?
          return Result.new(success?: false, error: "La reserva no tiene una seña pagada para cobrar el saldo restante.", status: :unprocessable_entity)
        end

        amount = @reservation.remaining_balance
        if amount <= 0
          return Result.new(success?: false, error: "El saldo pendiente a cobrar debe ser mayor a cero.", status: :unprocessable_entity)
        end

        payment = Payment.create!(
          reservation: @reservation,
          collected_by_user: @actor,
          amount: amount,
          kind: :remaining_balance,
          payment_method: @payment_method,
          paid_at: Time.current,
          notes: @notes.presence
        )

        @reservation.update!(payment_status: :paid)
      end

      Result.new(success?: true, reservation: @reservation, payment: payment, status: :ok)
    rescue ActiveRecord::RecordInvalid => e
      Result.new(success?: false, error: e.record.errors.full_messages.join(", "), status: :unprocessable_entity)
    end
  end
end
