class JsonWebToken
  SECRET_KEY = Rails.application.secret_key_base
  ALGORITHM = "HS256".freeze

  def self.encode(payload, exp = nil)
    data = payload.with_indifferent_access
    if data[:user_id].present? && !data.key?(:token_version)
      data[:token_version] = User.find_by(id: data[:user_id])&.token_version
    end
    expiration = exp || (Time.current + 24.hours)
    data[:exp] = expiration.to_i
    JWT.encode(data, SECRET_KEY, ALGORITHM)
  end

  def self.decode(token)
    decoded = JWT.decode(token, SECRET_KEY, true, { algorithm: ALGORITHM })[0]
    ActiveSupport::HashWithIndifferentAccess.new(decoded)
  rescue JWT::DecodeError, JWT::ExpiredSignature
    nil
  end
end
