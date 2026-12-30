module Reservations
  class ConcurrencyConflict < StandardError; end

  class OverlapConflict < StandardError
    TRIGGER_MESSAGE = "reservation overlap".freeze

    def self.from_statement(error)
      return unless error.message.include?(TRIGGER_MESSAGE)

      new("La cancha ya se encuentra reservada en el horario seleccionado.")
    end
  end
end
