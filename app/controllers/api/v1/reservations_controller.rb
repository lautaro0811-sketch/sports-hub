module Api
  module V1
    class ReservationsController < BaseController
      before_action -> { require_role!(:client) }

      def index
        @reservations = current_user.reservations
                                    .includes(court: :sports_complex)
                                    .order(reservation_date: :desc, start_time: :desc)

        render json: @reservations.map { |r| reservation_payload(r, include_court: true) }, status: :ok
      end

      def show
        @reservation = current_user.reservations.includes(court: :sports_complex).find(params[:id])

        render json: reservation_payload(@reservation, include_court: true), status: :ok
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Reserva no encontrada o no autorizada" }, status: :not_found
      end

      def create
        Reservations::ConcurrencyRetry.with_retry do
          Reservations::ImmediateTransaction.with_immediate do
            @reservation = current_user.reservations.build(reservation_params)
            @reservation.created_by_user = current_user

            if @reservation.save
              ReservationMailer.confirmation_email(@reservation).deliver_later
              render json: reservation_payload(@reservation, include_court: false), status: :created
            else
              render json: { errors: @reservation.errors.full_messages }, status: :unprocessable_entity
            end
          end
        end
      rescue Reservations::ConcurrencyConflict
        render json: { error: "La reserva no pudo confirmarse por concurrencia. Intentá nuevamente." },
               status: :unprocessable_entity
      rescue ActiveRecord::StatementInvalid => e
        overlap = Reservations::OverlapConflict.from_statement(e)
        raise unless overlap

        render json: { errors: [ overlap.message ] }, status: :unprocessable_entity
      end

      def destroy
        @reservation = current_user.reservations.find(params[:id])
        result = Reservations::CancelService.new(
          reservation: @reservation,
          actor: current_user
        ).call

        if result.success?
          render json: {
            message: "Reserva cancelada exitosamente",
            reservation: reservation_payload(@reservation, include_court: false)
          }, status: :ok
        else
          if result.status == :unprocessable_entity
            render json: { errors: [ result.error ] }, status: result.status
          else
            render json: { error: result.error }, status: result.status
          end
        end
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Reserva no encontrada o no autorizada" }, status: :not_found
      end

      private

      def reservation_params
        params.require(:reservation).permit(
          :court_id,
          :reservation_date,
          :start_time,
          :end_time
        )
      end

      def reservation_payload(reservation, include_court: false)
        payload = {
          id: reservation.id,
          user_id: reservation.user_id,
          court_id: reservation.court_id,
          reservation_date: reservation.reservation_date,
          start_time: reservation.start_time,
          end_time: reservation.end_time,
          status: reservation.status,
          payment_status: reservation.payment_status,
          total_price: reservation.total_price,
          deposit_amount: reservation.deposit_amount,
          deposit_paid_at: reservation.deposit_paid_at,
          created_at: reservation.created_at,
          updated_at: reservation.updated_at
        }

        if include_court && reservation.court.present?
          payload[:court] = {
            id: reservation.court.id,
            name: reservation.court.name,
            surface_type: reservation.court.surface_type,
            sports_complex: reservation.court.sports_complex && {
              id: reservation.court.sports_complex.id,
              name: reservation.court.sports_complex.name,
              address: reservation.court.sports_complex.address
            }
          }
        end

        payload
      end
    end
  end
end
