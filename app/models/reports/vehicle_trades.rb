# Money that went into vehicles and came back from them.
class Reports::VehicleTrades < Reports::AssetTransfers
  private
    def paying_types = %w[Depository CreditCard Investment Crypto]

    def transactions
      family.transactions.where(id: other_halves(:outflow_transaction_id, :inflow_transaction_id, "Vehicle"))
        .or(family.transactions.where(id: other_halves(:inflow_transaction_id, :outflow_transaction_id, "Vehicle")))
    end
end
