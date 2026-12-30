module Api
  module V1
    class BaseController < ActionController::API
      before_action :authenticate_api_user!

      attr_reader :current_user

      private

      def authenticate_api_user!
        token = extract_token_from_header
        decoded = JsonWebToken.decode(token) if token
        user = User.find_by(id: decoded[:user_id]) if decoded
        token_version = decoded[:token_version] if decoded

        if user&.active? && token_version.present? && token_version.to_i == user.token_version
          @current_user = user
        else
          render json: { error: "No autorizado. Token inválido, ausente o cuenta desactivada." }, status: :unauthorized
        end
      end

      def extract_token_from_header
        header = request.headers["Authorization"]
        return nil unless header.present?

        scheme, token = header.split(" ", 2)
        return nil unless scheme == "Bearer" && token.present?

        token
      end

      def require_role!(*roles)
        allowed = roles.map(&:to_s)
        return if current_user && allowed.include?(current_user.role)

        render json: { error: "Acceso denegado: no tenés permisos para realizar esta acción." }, status: :forbidden
      end
    end
  end
end
