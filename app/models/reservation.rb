class Reservation < ApplicationRecord
  belongs_to :court
  belongs_to :user, optional: true
  belongs_to :created_by_user, class_name: "User", optional: true
  belongs_to :updated_by_user, class_name: "User", optional: true
  belongs_to :cancelled_by_user, class_name: "User", optional: true
  has_many :payments, dependent: :restrict_with_error
  belongs_to :reprogrammed_from_reservation, class_name: "Reservation", optional: true
  has_many :reprogrammed_reservations, class_name: "Reservation",
           foreign_key: :reprogrammed_from_reservation_id,
           dependent: :restrict_with_error
  has_one :origin_credit, class_name: "ReservationCredit",
          foreign_key: :origin_reservation_id,
          dependent: :restrict_with_error
  has_one :destination_credit, class_name: "ReservationCredit",
          foreign_key: :destination_reservation_id,
          dependent: :restrict_with_error

  enum :status, { pending: 0, confirmed: 1, cancelled: 2 }, default: :pending
  enum :payment_status, { unpaid: 0, partially_paid: 1, paid: 2 }, default: :unpaid

  scope :by_sports_complex, ->(complex_id) {
    joins(:court).where(courts: { sports_complex_id: complex_id }) if complex_id.present?
  }

  scope :by_status, ->(status) {
    where(status: status) if status.present?
  }

  scope :ordered_by_date, ->(direction = :desc) {
    dir = direction.to_s.downcase == "asc" ? :asc : :desc
    order(reservation_date: dir, start_time: dir)
  }

  scope :for_date, ->(date) {
    where(reservation_date: date) if date.present?
  }

  scope :not_cancelled, -> {
    where.not(status: :cancelled)
  }

  scope :in_progress_at, ->(time_str) {
    where(
      "strftime('%H:%M:%S', reservations.start_time) <= ? AND strftime('%H:%M:%S', reservations.end_time) > ?",
      time_str,
      time_str
    )
  }

  scope :after_time, ->(time_str) {
    where("strftime('%H:%M:%S', reservations.start_time) > ?", time_str)
  }

  scope :finished_before, ->(time_str) {
    where("strftime('%H:%M:%S', reservations.end_time) <= ?", time_str)
  }

  validates :reservation_date, :start_time, :end_time, :total_price, presence: true
  validate :customer_or_contact_present
  validate :valid_time_range
  validate :reservation_date_cannot_be_in_the_past, if: :should_validate_future_date?
  validate :no_overlapping_reservations
  validate :validate_economic_changes_for_payment_status, on: :update

  before_validation :calculate_total_price, on: :create

  CANCELLATION_DEADLINE_HOURS = 24
  ECONOMIC_FIELDS = %w[court_id reservation_date start_time end_time].freeze

  def customer_name
    user&.name.presence || contact_name.presence || "Cliente sin datos"
  end

  def customer_phone
    user&.phone.presence || contact_phone.presence
  end

  def customer_email
    user&.email.presence
  end

  def start_datetime
    return nil if reservation_date.blank? || start_time.blank?

    Time.zone.local(
      reservation_date.year,
      reservation_date.month,
      reservation_date.day,
      start_time.hour,
      start_time.min,
      start_time.sec
    )
  end

  def recalculate_total_price!
    return if court.blank? || reservation_date.blank? || start_time.blank? || end_time.blank?

    self.total_price = court.calculate_price(reservation_date, start_time, end_time)
  end

  # ── Seña / Depósito ──

  def economic_fields_changed?
    (changed & ECONOMIC_FIELDS).any?
  end

  def recorded_deposit_amount
    deposit_sum = payments.where(kind: :deposit).sum(:amount)
    deposit_sum.positive? ? deposit_sum.to_d : (deposit_amount || 0).to_d
  end

  def calculate_required_deposit
    (total_price * 0.30).round(2)
  end

  def total_paid_amount
    recorded_deposit_amount +
      payments.where.not(kind: :deposit).sum(:amount).to_d +
      applied_credit_amount
  end

  def applied_credit_amount
    destination_credit&.used? ? destination_credit.amount.to_d : 0.to_d
  end

  def remaining_balance
    [ total_price.to_d - total_paid_amount, 0.to_d ].max
  end

  def pending_balance
    return 0.to_d if paid? || cancelled?

    remaining_balance
  end

  def can_collect_remaining?
    partially_paid? && !cancelled? && !paid?
  end

  # ── Cancelación ──

  def can_be_cancelled?
    return false if cancelled?
    return false if start_datetime.blank?

    start_datetime >= CANCELLATION_DEADLINE_HOURS.hours.from_now
  end

  def cancel!(cancelled_by: nil, reason: nil, allow_override: false, require_reason: true,
              allow_paid_reschedule: false)
    if cancelled?
      errors.add(:base, "La reserva ya se encuentra cancelada.")
      return false
    end

    if paid? && !allow_paid_reschedule
      errors.add(:base, "Una reserva completamente pagada solo puede cancelarse mediante reprogramación.")
      return false
    end

    override_used = false
    unless can_be_cancelled?
      if allow_override
        if require_reason && reason.blank?
          errors.add(:base, "Debés indicar un motivo para cancelar fuera del plazo de #{CANCELLATION_DEADLINE_HOURS} horas.")
          return false
        end
        override_used = true
      else
        errors.add(
          :base,
          "No es posible cancelar la reserva: debe realizarse con al menos #{CANCELLATION_DEADLINE_HOURS} horas de anticipación."
        )
        return false
      end
    end

    update(
      status: :cancelled,
      cancelled_by_user: cancelled_by,
      cancelled_at: Time.current,
      cancellation_reason: reason.presence,
      cancellation_deadline_override: override_used
    )
  end

  private

  def should_validate_future_date?
    new_record? || reservation_date_changed?
  end

  def validate_economic_changes_for_payment_status
    return unless economic_fields_changed?

    if paid?
      errors.add(:base, "No se puede modificar la cancha, fecha u horario de una reserva completamente pagada.")
    elsif partially_paid?
      min_total = recorded_deposit_amount
      if total_price.to_d < min_total
        errors.add(:total_price, "no puede ser inferior al importe de la seña ya registrada ($#{format('%.2f', min_total)}).")
      end
    end
  end

  def customer_or_contact_present
    return if user_id.present? || contact_name.present?

    errors.add(:base, "Debe asociarse un cliente registrado o indicarse el nombre de contacto.")
  end

  def valid_time_range
    return if start_time.blank? || end_time.blank?

    start_sec = PricingRule.seconds_since_midnight_for(start_time)
    end_sec = PricingRule.seconds_since_midnight_for(end_time)
    if start_sec.present? && end_sec.present? && end_sec <= start_sec
      errors.add(:end_time, "debe ser posterior a la hora de inicio")
    end
  end

  def calculate_total_price
    return if total_price.present? || court.blank? || start_time.blank? || end_time.blank?

    self.total_price = court.calculate_price(reservation_date, start_time, end_time)
  end

  # no reservar fechas anteriores
  def reservation_date_cannot_be_in_the_past
    return if reservation_date.blank?

    if reservation_date < Date.current
      errors.add(:reservation_date, "no puede ser en el pasado")
    end
  end

  # evita la colision
  def no_overlapping_reservations
    return if court_id.blank? || reservation_date.blank? || start_time.blank? || end_time.blank?

    overlapping = Reservation.where(court_id: court_id, reservation_date: reservation_date)
                             .where.not(id: id)
                             .where.not(status: :cancelled)
                             .where("start_time < ? AND end_time > ?", end_time, start_time)

    if overlapping.exists?
      errors.add(:base, "La cancha ya se encuentra reservada en el horario seleccionado")
    end
  end
end
