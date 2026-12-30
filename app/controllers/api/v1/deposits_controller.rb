module Api
  module V1
    class DepositsController < BaseController
      skip_before_action :authenticate_api_user!, only: :webhook
      before_action -> { require_role!(:client) }, only: %i[create simulate]

      # POST /api/v1/deposits
      # Genera una preferencia de pago por el monto de la seña (30% del total).
      def create
        reservation = current_user.reservations.find(params[:reservation_id])

        unless reservation.pending?
          return render json: { error: "La reserva debe estar pendiente para generar el pago de seña" },
                        status: :unprocessable_entity
        end

        deposit = reservation.calculate_required_deposit
        gateway = PaymentGateway::Mock.new
        preference = gateway.create_preference(reservation, deposit)

        render json: {
          reservation_id: reservation.id,
          deposit_amount: deposit,
          total_price: reservation.total_price,
          init_point: preference[:init_point],
          preference_id: preference[:id]
        }, status: :created
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Reserva no encontrada o no autorizada" }, status: :not_found
      end

      # POST /api/v1/deposits/simulate
      # Simulación académica autenticada del pago de seña (30%).
      # Habilitada únicamente en development/test (desactivada en producción).
      def simulate
        unless mock_payments_enabled?
          return render json: { error: "La simulación de pagos está deshabilitada en este entorno." },
                        status: :forbidden
        end

        reservation = current_user.reservations.find(params[:reservation_id])

        Reservations::ConcurrencyRetry.with_retry do
          reservation.reload
          ActiveRecord::Base.transaction do
            unless reservation.pending? && reservation.unpaid?
              return render json: { error: "La reserva debe estar pendiente y sin abonar para registrar la seña." },
                            status: :unprocessable_entity
            end

            deposit = reservation.calculate_required_deposit

            Payment.create!(
              reservation: reservation,
              collected_by_user: current_user,
              amount: deposit,
              kind: :deposit,
              payment_method: :mercado_pago,
              paid_at: Time.current,
              notes: "Seña simulada (entorno #{Rails.env})"
            )

            reservation.update!(
              payment_status: :partially_paid,
              status: :confirmed,
              deposit_amount: deposit,
              deposit_paid_at: Time.current
            )
          end
        end

        render json: { status: "ok", reservation_id: reservation.id }, status: :ok
      rescue Reservations::ConcurrencyConflict
        render json: { error: "El pago no pudo registrarse por concurrencia. Intentá nuevamente." },
               status: :unprocessable_entity
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Reserva no encontrada o no autorizada" }, status: :not_found
      end

      # POST /api/v1/deposits/webhook
      # Deshabilitado en producción / sin secreto configurado hasta integrar firma real de pasarela.
      def webhook
        expected_secret = ENV["DEPOSIT_WEBHOOK_SECRET"].to_s
        if Rails.env.production? || expected_secret.blank?
          return render json: { error: "Webhook de pagos deshabilitado en este entorno." },
                        status: :forbidden
        end

        provided_secret = request.headers["X-Webhook-Secret"].to_s
        unless ActiveSupport::SecurityUtils.secure_compare(provided_secret, expected_secret)
          return render json: { error: "Firma o secreto de webhook inválido." },
                        status: :unauthorized
        end

        reservation = Reservation.find_by!(id: params[:reservation_id])

        Reservations::ConcurrencyRetry.with_retry do
          reservation.reload
          ActiveRecord::Base.transaction do
            if reservation.cancelled?
              return render json: { error: "No se puede registrar un depósito sobre una reserva cancelada." },
                            status: :unprocessable_entity
            end

            if reservation.partially_paid? || reservation.paid?
              return render json: { error: "El depósito ya fue registrado para esta reserva" },
                            status: :unprocessable_entity
            end

            deposit = reservation.calculate_required_deposit

            Payment.create!(
              reservation: reservation,
              collected_by_user: nil,
              amount: deposit,
              kind: :deposit,
              payment_method: :mercado_pago,
              paid_at: Time.current,
              notes: "Confirmado vía webhook autenticado"
            )

            reservation.update!(
              payment_status: :partially_paid,
              status: :confirmed,
              deposit_amount: deposit,
              deposit_paid_at: Time.current
            )
          end
        end

        render json: { status: "ok", reservation_id: reservation.id }, status: :ok
      rescue Reservations::ConcurrencyConflict
        render json: { error: "El pago no pudo registrarse por concurrencia. Intentá nuevamente." },
               status: :unprocessable_entity
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Reserva no encontrada" }, status: :not_found
      end

      private

      def mock_payments_enabled?
        !Rails.env.production? && (Rails.env.development? || Rails.env.test? || ENV["ENABLE_MOCK_PAYMENTS"] == "true")
      end
    end
  end
end
