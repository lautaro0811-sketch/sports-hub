class Payment < ApplicationRecord
  belongs_to :reservation
  belongs_to :collected_by_user, class_name: "User", optional: true

  enum :kind, {
    deposit: 0,
    remaining_balance: 1
  }

  enum :payment_method, {
    efectivo: 0,
    transferencia: 1,
    tarjeta_debito: 2,
    tarjeta_credito: 3,
    mercado_pago: 4
  }

  METHOD_LABELS = {
    "efectivo" => "Efectivo",
    "transferencia" => "Transferencia",
    "tarjeta_debito" => "Tarjeta de débito",
    "tarjeta_credito" => "Tarjeta de crédito",
    "mercado_pago" => "Mercado Pago"
  }.freeze

  validates :amount, presence: true, numericality: { greater_than: 0 }
  validates :kind, presence: true
  validates :payment_method, presence: true
  validates :paid_at, presence: true

  before_update :prevent_update
  before_destroy :prevent_destroy

  def method_label
    METHOD_LABELS[payment_method] || payment_method.to_s.humanize
  end

  def self.method_options_for_select
    METHOD_LABELS.map { |value, label| [ label, value ] }
  end

  private

  def prevent_update
    errors.add(:base, "Los pagos registrados son inmutables y no pueden modificarse.")
    throw :abort
  end

  def prevent_destroy
    errors.add(:base, "Los pagos registrados son inmutables y no pueden eliminarse.")
    throw :abort
  end
end
