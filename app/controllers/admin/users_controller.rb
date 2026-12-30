module Admin
  class UsersController < BaseController
    before_action :set_user, only: %i[edit update deactivate activate]
    before_action :load_sports_complexes, only: %i[new create edit update]

    def index
      users_scope = User.includes(:sports_complex).order(:name)
      users_scope = users_scope.where(role: params[:role]) if params[:role].present? && User.roles.key?(params[:role])
      @pagy, @users = pagy(users_scope, limit: 15)
    end

    def new
      @user = User.new(role: :client)
    end

    def create
      attrs = user_params.to_h
      raw_role = params.dig(:user, :role)
      if raw_role.present?
        if valid_role_value?(raw_role)
          attrs["role"] = raw_role.to_s
        else
          @user = User.new(attrs)
          @user.errors.add(:role, "no es un rol válido. Valores permitidos: #{User.roles.keys.join(', ')}.")
          return render :new, status: :unprocessable_entity
        end
      end

      @user = User.new(attrs)
      @user.sports_complex_id = nil unless @user.reception?

      if @user.save
        redirect_to admin_users_path, notice: "Usuario creado exitosamente."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit; end

    def update
      attrs = user_params.to_h
      attrs.delete("password") if attrs["password"].blank?
      attrs.delete("password_confirmation") if attrs["password_confirmation"].blank?

      raw_role = params.dig(:user, :role)
      if raw_role.present?
        unless valid_role_value?(raw_role)
          @user.errors.add(:role, "no es un rol válido. Valores permitidos: #{User.roles.keys.join(', ')}.")
          return render :edit, status: :unprocessable_entity
        end
        attrs["role"] = raw_role.to_s
      end

      attrs["sports_complex_id"] = nil unless attrs["role"].to_s == "reception" || (attrs["role"].blank? && @user.reception?)

      if @user.id == current_user.id && attrs["role"].present? && attrs["role"].to_s != "admin"
        @user.errors.add(:role, "no podés quitarte tu propio rol de administrador.")
        return render :edit, status: :unprocessable_entity
      end

      if @user.admin? && @user.id != current_user.id && attrs["role"].present? && attrs["role"].to_s != "admin"
        @user.errors.add(:role, "no se puede cambiar el rol de otra cuenta administradora.")
        return render :edit, status: :unprocessable_entity
      end

      if @user.update(attrs)
        redirect_to admin_users_path, notice: "Usuario actualizado exitosamente."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def deactivate
      if @user.id == current_user.id
        return redirect_to admin_users_path, alert: "No podés dar de baja tu propia cuenta."
      end

      if @user.admin? && @user.id != current_user.id
        return redirect_to admin_users_path, alert: "No se puede desactivar a otra cuenta administradora."
      end

      @user.deactivate!
      redirect_to admin_users_path, notice: "Usuario dado de baja correctamente."
    end

    def activate
      @user.activate!
      redirect_to admin_users_path, notice: "Usuario reactivado correctamente."
    end

    private

    def valid_role_value?(role)
      role.present? && User.roles.key?(role.to_s)
    end

    def set_user
      @user = User.find(params[:id])
    end

    def load_sports_complexes
      @sports_complexes = SportsComplex.order(:name)
    end

    def user_params
      params.require(:user).permit(:name, :email, :phone, :sports_complex_id, :password, :password_confirmation)
    end
  end
end
