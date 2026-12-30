module Reservations
  class ConcurrencyRetry
    MAX_ATTEMPTS = 5
    BASE_DELAY = 0.01

    def self.with_retry(max_attempts: MAX_ATTEMPTS)
      attempts = 0

      begin
        yield
      rescue SQLite3::BusyException, ActiveRecord::StatementInvalid => e
        raise unless busy_exception?(e)

        attempts += 1
        raise ConcurrencyConflict if attempts >= max_attempts

        sleep(BASE_DELAY * attempts)
        retry
      end
    end

    def self.busy_exception?(error)
      current = error
      while current
        return true if current.is_a?(SQLite3::BusyException)

        current = current.cause
      end
      false
    end
    private_class_method :busy_exception?
  end
end
