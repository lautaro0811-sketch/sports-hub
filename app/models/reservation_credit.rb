class ReservationCredit < ApplicationRecord
  belongs_to :user
  belongs_to :origin_reservation, class_name: "Reservation"
  belongs_to :destination_reservation, class_name: "Reservation", optional: true
  belongs_to :generated_by_user, class_name: "User", optional: true
  belongs_to :used_by_user, class_name: "User", optional: true

  enum :status, { available: 0, used: 1 }, default: :available

  validates :amount, presence: true, numericality: { greater_than: 0 }
  validates :generated_at, presence: true
  validates :origin_reservation_id, uniqueness: true
  validates :destination_reservation_id, uniqueness: true, allow_nil: true
  validate :used_credit_has_destination_and_usage_data

  private

  def used_credit_has_destination_and_usage_data
    return unless used?

    errors.add(:destination_reservation, "debe estar presente para un crédito utilizado") if destination_reservation.blank?
    errors.add(:used_at, "debe estar presente para un crédito utilizado") if used_at.blank?
    errors.add(:used_by_user, "debe estar presente para un crédito utilizado") if used_by_user.blank?
  end
end
