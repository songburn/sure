# Closes a whole part of the app by one environment variable. The code stays, so that updates from
# upstream merge as before; switched off, its addresses do not exist and whoever asks `enabled?`
# leaves it out. On unless the variable says otherwise.
class FeatureSwitch
  # Where closed addresses lead: the same answer as for an address that does not exist.
  CLOSED = ->(env) { raise ActionController::RoutingError, "Switched off: #{env["PATH_INFO"]}" }

  attr_reader :paths

  def self.closed?(request) = [ BankConnections, AiFeatures ].any? { |switch| switch.closed?(request) }

  def initialize(variable, paths:)
    @variable, @paths = variable, paths
  end

  def enabled? = ActiveModel::Type::Boolean.new.cast(ENV[@variable].presence || "true")

  def closed?(request) = !enabled? && request.path_info.match?(paths)
end
