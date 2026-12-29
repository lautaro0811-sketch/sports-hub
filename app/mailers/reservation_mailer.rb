class ReservationMailer < ApplicationMailer
  default from: "notificaciones@sportshub.com"

  def confirmation_email(reservation)
    @reservation = reservation
    @user = reservation.user
    return if @user.blank?

    @court = reservation.court
    @complex = @court.sports_complex

    mail(to: @user.email, subject: "Confirmación de tu reserva en #{@complex.name}")
  end

  def cancellation_email(reservation)
    @reservation = reservation
    @user = reservation.user
    return if @user.blank?

    @court = reservation.court
    @complex = @court.sports_complex

    mail(to: @user.email, subject: "Cancelación de tu reserva en #{@complex.name}")
  end
end
