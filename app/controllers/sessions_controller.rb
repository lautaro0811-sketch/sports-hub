class SessionsController < ApplicationController
  def new
    redirect_to admin_root_path if current_staff_user
  end

  def create
    raw_email = params[:email] || params.dig(:session, :email) || params.dig(:user, :email)
    raw_password = params[:password] || params.dig(:session, :password) || params.dig(:user, :password)

    email = raw_email.to_s.strip.downcase
    password = raw_password.to_s

    user = User.find_by("LOWER(email) = ?", email)

    if user&.authenticate(password)
      if !user.active?
        flash.now[:alert] = "Esta cuenta se encuentra desactivada. Contactá al administrador."
        render :new, status: :forbidden
      elsif user.staff?
        reset_session
        session[:user_id] = user.id
        handle_post_login_redirect(user)
      elsif user.client?
        reset_session
        session[:user_id] = user.id
        redirect_to login_path, alert: "Acceso denegado: este panel es exclusivo para personal del complejo."
      else
        flash.now[:alert] = "Acceso denegado: este panel es exclusivo para personal del complejo."
        render :new, status: :forbidden
      end
    else
      flash.now[:alert] = "Credenciales inválidas"
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    reset_session
    redirect_to login_path, notice: "Sesión cerrada correctamente."
  end

  private

  def handle_post_login_redirect(user)
    if user.admin?
      redirect_to admin_root_path, notice: "Bienvenido al panel de administración, #{user.name}."
    elsif user.reception?
      redirect_to admin_root_path, notice: "Bienvenido al panel de recepción, #{user.name}."
    else
      redirect_to login_path, alert: "Acceso denegado."
    end
  end
end
