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
      unless @actor&.staff?
        return Result.new(success?: false, error: "Acceso denegado: no tenés permisos para cancelar reservas.", status: :forbidden)
      end

      unless @actor.can_access_complex?(@reservation.court.sports_complex_id)
        return Result.new(success?: false, error: "Acceso denegado: la reserva pertenece a otro complejo.", status: :forbidden)
      end

      if @actor.reception?
        allow_override = true
        require_reason = false
      else
        allow_override = @actor.admin? && @override_deadline
        require_reason = true
      end

      if @reservation.cancel!(cancelled_by: @actor, reason: @reason, allow_override: allow_override, require_reason: require_reason)
        ReservationMailer.cancellation_email(@reservation).deliver_later if @reservation.customer_email.present?
        Result.new(success?: true, reservation: @reservation, status: :ok)
      else
        Result.new(success?: false, error: @reservation.errors.full_messages.join(", "), status: :unprocessable_entity)
      end
    end
  end
end
