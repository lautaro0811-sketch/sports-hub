module Reservations
  class ImmediateTransaction
    class NestedTransactionError < StandardError; end

    def self.with_immediate
      connection = ActiveRecord::Base.connection
      if connection.transaction_open?
        if Rails.env.test? && !connection.current_transaction.joinable?
          yield connection
          return
        end

        raise NestedTransactionError,
              "No se puede iniciar una transacción inmediata dentro de otra transacción abierta."
      end

      connection.raw_connection.execute("PRAGMA busy_timeout=5000")
      connection.transaction(requires_new: true) do
        yield connection
      end
    end
  end
end
