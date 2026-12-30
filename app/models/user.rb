class User < ApplicationRecord
  has_secure_password

  belongs_to :sports_complex, optional: true
  has_many :reservations, dependent: :restrict_with_error
  has_many :created_reservations, class_name: "Reservation", foreign_key: :created_by_user_id, dependent: :restrict_with_error
  has_many :updated_reservations, class_name: "Reservation", foreign_key: :updated_by_user_id, dependent: :restrict_with_error
  has_many :cancelled_reservations, class_name: "Reservation", foreign_key: :cancelled_by_user_id, dependent: :restrict_with_error
  has_many :collected_payments, class_name: "Payment", foreign_key: :collected_by_user_id, dependent: :restrict_with_error

  enum :role, { client: 0, admin: 1, reception: 2 }, default: :client

  scope :active, -> { where(active: true) }
  scope :inactive, -> { where(active: false) }

  validates :name, presence: true
  validates :email, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, length: { minimum: 6 }, if: -> { new_record? || !password.nil? }
  validates :role, presence: true, inclusion: { in: roles.keys }
  validates :sports_complex, presence: true, if: :reception?

  def staff?
    admin? || reception?
  end

  def deactivate!
    update!(active: false, token_version: token_version + 1)
  end

  def activate!
    update!(active: true)
  end

  def can_access_complex?(complex_id)
    return false unless active?
    return false if complex_id.blank?
    return true if admin?
    return false unless reception?

    sports_complex_id.present? && sports_complex_id.to_s == complex_id.to_s
  end
end
