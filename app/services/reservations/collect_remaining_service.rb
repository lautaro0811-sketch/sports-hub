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
      Reservations::ConcurrencyRetry.with_retry do
        payment = nil
        Reservations::ImmediateTransaction.with_immediate do |connection|
          @reservation.reload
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

          payment_record = Payment.new(
            reservation: @reservation,
            collected_by_user: @actor,
            amount: amount,
            kind: :remaining_balance,
            payment_method: @payment_method,
            paid_at: Time.current,
            notes: @notes.presence
          )
          unless payment_record.valid?
            return Result.new(success?: false, error: payment_record.errors.full_messages.join(", "), status: :unprocessable_entity)
          end

          now = Time.current
          sql = <<~SQL.squish
            INSERT INTO payments
              (reservation_id, collected_by_user_id, amount, kind, payment_method, paid_at, notes, created_at, updated_at)
            VALUES
              (#{connection.quote(@reservation.id)},
               #{connection.quote(@actor.id)},
               #{connection.quote(amount)},
               #{Payment.kinds[:remaining_balance]},
               #{Payment.payment_methods[@payment_method]},
               #{connection.quote(now)},
               #{connection.quote(@notes.presence)},
               #{connection.quote(now)},
               #{connection.quote(now)})
          SQL
          connection.exec_insert(sql)
          payment_id = connection.raw_connection.last_insert_row_id
          connection.exec_update(
            "UPDATE reservations SET payment_status = #{Reservation.payment_statuses[:paid]}, updated_at = #{connection.quote(now)} WHERE id = #{connection.quote(@reservation.id)}"
          )
          @reservation.reload
          payment = Payment.find(payment_id)
        end
      end

      Result.new(success?: true, reservation: @reservation, payment: payment, status: :ok)
    rescue ActiveRecord::RecordInvalid => e
      Result.new(success?: false, error: e.record.errors.full_messages.join(", "), status: :unprocessable_entity)
    rescue Reservations::ConcurrencyConflict
      Result.new(success?: false, error: "El cobro no pudo completarse por concurrencia. Intentá nuevamente.", status: :unprocessable_entity)
    end
  end
end
