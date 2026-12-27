# One switch for everything that connects the app to a bank, a broker or an exchange. The code stays,
# so that updates from upstream merge as before; switched off, none of it can be reached or runs.
# Prices and exchange rates are not part of it.
module BankConnections
  # `/<provider>_items/…`, the page that sets providers up, and what Plaid calls from outside.
  PATHS = %r{\A/(\w+_items|settings/(providers|bank_sync)|webhooks/plaid(_eu)?)(/|\.|\z)}

  # Where the closed addresses lead: the same answer as for an address that does not exist.
  CLOSED = ->(env) { raise ActionController::RoutingError, "Bank connections are switched off: #{env["PATH_INFO"]}" }

  def self.enabled?
    ActiveModel::Type::Boolean.new.cast(ENV["BANK_CONNECTIONS_ENABLED"].presence || "true")
  end

  def self.closed?(request)
    !enabled? && request.path_info.match?(PATHS)
  end
end
