module Admin
  class BaseController < ApplicationController
    before_action :authenticate_staff!
    before_action :require_admin!

    layout "admin"

    private

    def authenticate_staff!
      if current_user.nil?
        respond_to do |format|
          format.html { redirect_to login_path, alert: "Debes iniciar sesión para acceder al panel." }
          format.turbo_stream { redirect_to login_path, alert: "Debes iniciar sesión para acceder al panel." }
          format.json { render json: { error: "No autenticado." }, status: :unauthorized }
        end
      elsif !current_user.staff?
        render_forbidden("Acceso denegado: este panel es exclusivo para personal del complejo.")
      elsif current_user.reception? && current_user.sports_complex_id.blank?
        render_forbidden("Tu cuenta de recepción no tiene un complejo asignado. Contactá al administrador.")
      end
    end

    def require_admin!
      return if current_user&.admin?

      render_forbidden("Acceso denegado: se requieren permisos de administrador.")
    end

    def render_forbidden(message = "Acceso denegado: no tenés permisos para realizar esta acción.")
      @forbidden_message = message
      respond_to do |format|
        format.html { render "admin/errors/forbidden", status: :forbidden }
        format.turbo_stream { render html: ERB::Util.html_escape(message), status: :forbidden }
        format.json { render json: { error: message }, status: :forbidden }
      end
    end

    def render_not_found(message = "Recurso no encontrado.")
      respond_to do |format|
        format.html { render plain: message, status: :not_found }
        format.turbo_stream { render html: ERB::Util.html_escape(message), status: :not_found }
        format.json { render json: { error: message }, status: :not_found }
      end
    end

    def scoped_reservations
      if current_user.admin?
        Reservation.all
      else
        Reservation.by_sports_complex(current_user.sports_complex_id)
      end
    end

    def scoped_courts
      if current_user.admin?
        Court.all
      else
        Court.by_sports_complex(current_user.sports_complex_id)
      end
    end

    def scoped_sports_complexes
      if current_user.admin?
        SportsComplex.order(:name)
      else
        SportsComplex.where(id: current_user.sports_complex_id).order(:name)
      end
    end

    def resolve_complex_filter!(raw_complex_id)
      if current_user.admin?
        raw_complex_id.presence
      else
        if raw_complex_id.present? && raw_complex_id.to_s != current_user.sports_complex_id.to_s
          render_forbidden("Acceso denegado: no tenés permisos para consultar otro complejo deportivo.")
          return nil
        end
        current_user.sports_complex_id.to_s
      end
    end
  end
end
