module Admin
  class ReservationsController < BaseController
    skip_before_action :require_admin!, only: %i[index show new create edit update cancel collect_remaining reschedule]
    before_action :set_reservation, only: %i[show edit update cancel collect_remaining reschedule]

    def index
      @selected_complex_id = resolve_complex_filter!(params[:sports_complex_id])
      return if performed?

      @sports_complexes = scoped_sports_complexes

      reservations_scope = scoped_reservations
                             .includes(:user, :payments, court: [ :sports_complex, :sport ])
                             .by_sports_complex(@selected_complex_id)
                             .by_status(params[:status])
                             .ordered_by_date(params[:order_by_date])

      @pagy, @reservations = pagy(reservations_scope, limit: 10)

      respond_to do |format|
        format.html
        format.json do
          render json: {
            reservations: @reservations.map { |r| reservation_json_payload(r) },
            pagination: { page: @pagy.page, pages: @pagy.pages, count: @pagy.count }
          }
        end
      end
    end

    def show
      respond_to do |format|
        format.html
        format.json { render json: reservation_json_payload(@reservation) }
      end
    end

    def new
      @reservation = Reservation.new(reservation_date: Date.current)
      load_form_collections
    end

    def create
      saved = false
      Reservations::ConcurrencyRetry.with_retry do
        Reservations::ImmediateTransaction.with_immediate do
          @reservation = Reservation.new(reservation_create_params)
          @reservation.created_by_user = current_user
          @reservation.payment_status = :unpaid

          requested_court_id = reservation_create_params[:court_id]
          if requested_court_id.present?
            allowed_court = scoped_courts.find_by(id: requested_court_id)
            return render_not_found("Cancha no encontrada.") if allowed_court.nil?

            @reservation.court = allowed_court
          end

          saved = @reservation.save
        end
      end

      if saved
        ReservationMailer.confirmation_email(@reservation).deliver_later if @reservation.customer_email.present?
        redirect_to admin_reservation_path(@reservation), notice: "Reserva creada exitosamente."
      else
        load_form_collections
        render :new, status: :unprocessable_entity
      end
    rescue Reservations::ConcurrencyConflict
      redirect_to admin_reservations_path, alert: "La reserva no pudo crearse por concurrencia. Intentá nuevamente."
    rescue ActiveRecord::StatementInvalid => e
      overlap = Reservations::OverlapConflict.from_statement(e)
      raise unless overlap

      @reservation.errors.add(:base, overlap.message)
      load_form_collections
      render :new, status: :unprocessable_entity
    end

    def edit
      if @reservation.cancelled?
        return redirect_to admin_reservation_path(@reservation), alert: "No se puede modificar una reserva cancelada."
      end

      load_form_collections
    end

    def update
      attrs = reservation_update_params
      if attrs[:court_id].present?
        allowed_court = scoped_courts.find_by(id: attrs[:court_id])
        return render_not_found("Cancha no encontrada.") if allowed_court.nil?
      end

      not_found = false
      cancelled = false
      saved = false
      begin
        Reservations::ConcurrencyRetry.with_retry do
          Reservations::ImmediateTransaction.with_immediate do
            @reservation.reload
            not_found = false
            cancelled = false
            saved = false

            unless current_user.can_access_complex?(@reservation.court.sports_complex_id)
              not_found = true
              next
            end

            if @reservation.cancelled?
              cancelled = true
              next
            end

            @reservation.assign_attributes(attrs)
            @reservation.updated_by_user = current_user
            if !@reservation.paid? && @reservation.economic_fields_changed?
              @reservation.recalculate_total_price!
            end
            saved = @reservation.save
            if saved && @reservation.partially_paid? && @reservation.total_paid_amount >= @reservation.total_price.to_d
              @reservation.update!(payment_status: :paid)
            end
          end
        end
      rescue Reservations::ConcurrencyConflict
        return render json: { error: "La reserva no pudo modificarse por concurrencia. Intentá nuevamente." },
                      status: :unprocessable_entity
      rescue ActiveRecord::StatementInvalid => e
        overlap = Reservations::OverlapConflict.from_statement(e)
        raise unless overlap

        @reservation.errors.add(:base, overlap.message)
        load_form_collections
        return render :edit, status: :unprocessable_entity
      end

      return render_not_found("Reserva no encontrada.") if not_found

      if cancelled
        return redirect_to admin_reservation_path(@reservation), alert: "No se puede modificar una reserva cancelada."
      end

      if saved
        redirect_to admin_reservation_path(@reservation), notice: "Reserva actualizada exitosamente."
      else
        load_form_collections
        render :edit, status: :unprocessable_entity
      end
    end

    def cancel
      result = Reservations::CancelService.new(
        reservation: @reservation,
        actor: current_user,
        reason: params[:cancellation_reason],
        override_deadline: params[:override_deadline]
      ).call

      respond_to do |format|
        if result.success?
          format.html { redirect_to admin_reservation_path(@reservation), notice: "Reserva cancelada exitosamente." }
          format.json { render json: { message: "Reserva cancelada exitosamente.", reservation: reservation_json_payload(@reservation) }, status: :ok }
        else
          format.html { redirect_to admin_reservation_path(@reservation), alert: result.error }
          format.json { render json: { error: result.error }, status: result.status }
        end
      end
    end

    def collect_remaining
      result = Reservations::CollectRemainingService.new(
        reservation: @reservation,
        actor: current_user,
        payment_method: params[:payment_method],
        notes: params[:notes]
      ).call

      respond_to do |format|
        if result.success?
          format.turbo_stream
          format.html { redirect_to fallback_redirect_path, notice: "Pago completado exitosamente." }
          format.json { render json: { message: "Pago completado exitosamente.", reservation: reservation_json_payload(@reservation) }, status: :ok }
        else
          format.turbo_stream { render html: result.error, status: result.status }
          format.html { redirect_to fallback_redirect_path, alert: result.error }
          format.json { render json: { error: result.error }, status: result.status }
        end
      end
    end

    def reschedule
      result = Reservations::RescheduleService.new(
        origin: @reservation,
        actor: current_user,
        court_id: params[:court_id],
        reservation_date: params[:reservation_date],
        start_time: params[:start_time],
        end_time: params[:end_time],
        target_user_id: params[:target_user_id],
        payment_method: params[:payment_method],
        notes: params[:notes]
      ).call

      respond_to do |format|
        if result.success?
          format.html { redirect_to admin_reservation_path(result.reservation), notice: "Reserva reprogramada exitosamente." }
          format.json { render json: { message: "Reserva reprogramada exitosamente.", reservation: reservation_json_payload(result.reservation), credit: { id: result.credit.id, amount: result.credit.amount.to_f, status: result.credit.status } }, status: :ok }
        else
          format.html { redirect_to admin_reservation_path(@reservation), alert: result.error }
          format.json { render json: { error: result.error }, status: result.status }
        end
      end
    end

    private

    def set_reservation
      record = scoped_reservations
                 .includes(:user, :created_by_user, :updated_by_user, :cancelled_by_user, payments: :collected_by_user, court: [ :sports_complex, :sport ])
                 .find_by(id: params[:id])

      return render_not_found("Reserva no encontrada.") if record.nil?

      @reservation = record
    end

    def load_form_collections
      @courts = scoped_courts.active.includes(:sports_complex, :sport).order("sports_complexes.name", "courts.name")
      @clients = User.client.active.order(:name)
    end

    def reservation_create_params
      permitted = params.require(:reservation).permit(
        :court_id,
        :user_id,
        :contact_name,
        :contact_phone,
        :reservation_date,
        :start_time,
        :end_time,
        :status
      )
      permitted[:status] = "pending" unless %w[pending confirmed].include?(permitted[:status])
      permitted
    end

    def reservation_update_params
      permitted = params.require(:reservation).permit(
        :court_id,
        :user_id,
        :contact_name,
        :contact_phone,
        :reservation_date,
        :start_time,
        :end_time,
        :status
      )
      permitted.delete(:status) if permitted[:status].present? && !%w[pending confirmed].include?(permitted[:status])
      permitted
    end

    def fallback_redirect_path
      request.referer.presence || admin_root_path
    end

    def reservation_json_payload(reservation)
      payload = {
        id: reservation.id,
        reservation_date: reservation.reservation_date,
        start_time: reservation.start_time&.strftime("%H:%M"),
        end_time: reservation.end_time&.strftime("%H:%M"),
        status: reservation.status,
        payment_status: reservation.payment_status,
        customer_name: reservation.customer_name,
        customer_phone: reservation.customer_phone,
        total_price: reservation.total_price.to_f,
        deposit_amount: reservation.deposit_amount&.to_f,
        remaining_balance: reservation.pending_balance.to_f,
        pending_balance: reservation.pending_balance.to_f,
        court: {
          id: reservation.court.id,
          name: reservation.court.name,
          sport: reservation.court.sport.name,
          sports_complex_id: reservation.court.sports_complex_id,
          sports_complex_name: reservation.court.sports_complex.name
        }
      }

      if current_user.admin?
        payload[:payments] = reservation.payments.map do |p|
          {
            id: p.id,
            kind: p.kind,
            amount: p.amount.to_f,
            payment_method: p.payment_method,
            paid_at: p.paid_at,
            collected_by: p.collected_by_user&.name
          }
        end
      end

      payload
    end
  end
end
