# Everything that connects the app to a bank, a broker or an exchange: `/<provider>_items/…`, the
# page that sets providers up, and what Plaid calls from outside. Prices and exchange rates are not
# part of it.
BankConnections = FeatureSwitch.new(
  "BANK_CONNECTIONS_ENABLED",
  paths: %r{\A/(\w+_items|settings/(providers|bank_sync)|webhooks/plaid(_eu)?)(/|\.|\z)}
)
