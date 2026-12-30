module Reservations
  class CancelService
    Result = Struct.new(:success?, :reservation, :error, :status, keyword_init: true)

    def initialize(reservation:, actor:, reason: nil, override_deadline: false)
      @reservation = reservation
      @actor = actor
      @reason = reason.to_s.strip
      @override_deadline = ActiveModel::Type::Boolean.new.cast(override_deadline)
    end

    def call
      unless @actor&.staff? || @actor&.client?
        return Result.new(success?: false, error: "Acceso denegado: no tenés permisos para cancelar reservas.", status: :forbidden)
      end

      if @actor.client?
        unless @reservation.user_id == @actor.id
          return Result.new(success?: false, error: "Acceso denegado: la reserva pertenece a otro cliente.", status: :forbidden)
        end
      elsif !@actor.can_access_complex?(@reservation.court.sports_complex_id)
        return Result.new(success?: false, error: "Acceso denegado: la reserva pertenece a otro complejo.", status: :forbidden)
      end

      if @actor.client?
        allow_override = false
        require_reason = false
      elsif @actor.reception?
        allow_override = true
        require_reason = false
      else
        allow_override = @actor.admin? && @override_deadline
        require_reason = true
      end

      cancelled = false
      Reservations::ConcurrencyRetry.with_retry do
        Reservations::ImmediateTransaction.with_immediate do |connection|
          @reservation.reload
          @reservation.errors.clear
          if @reservation.cancelled?
            @reservation.errors.add(:base, "La reserva ya se encuentra cancelada.")
            next
          end
          if @reservation.paid?
            @reservation.errors.add(:base, "Una reserva completamente pagada solo puede cancelarse mediante reprogramación.")
            next
          end

          override_used = false
          unless @reservation.can_be_cancelled?
            if allow_override
              if require_reason && @reason.blank?
                @reservation.errors.add(:base, "Debés indicar un motivo para cancelar fuera del plazo de 24 horas.")
                next
              end
              override_used = true
            else
              @reservation.errors.add(:base, "No es posible cancelar la reserva: debe realizarse con al menos 24 horas de anticipación.")
              next
            end
          end

          now = Time.current
          reason = @reason.presence
          sql = <<~SQL.squish
            UPDATE reservations
            SET status = #{Reservation.statuses[:cancelled]},
                cancelled_by_user_id = #{connection.quote(@actor.id)},
                cancelled_at = #{connection.quote(now)},
                cancellation_reason = #{connection.quote(reason)},
                cancellation_deadline_override = #{connection.quote(override_used)},
                updated_at = #{connection.quote(now)}
            WHERE id = #{connection.quote(@reservation.id)}
          SQL
          connection.exec_update(sql)
          @reservation.reload
          cancelled = true
        end
      end

      if cancelled
        ReservationMailer.cancellation_email(@reservation).deliver_later if @reservation.customer_email.present?
        Result.new(success?: true, reservation: @reservation, status: :ok)
      else
        Result.new(success?: false, error: @reservation.errors.full_messages.join(", "), status: :unprocessable_entity)
      end
    rescue Reservations::ConcurrencyConflict
      Result.new(success?: false, error: "La reserva no pudo cancelarse por concurrencia. Intentá nuevamente.", status: :unprocessable_entity)
    end
  end
end
