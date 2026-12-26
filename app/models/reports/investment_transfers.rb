# Money that went into investments and came back from them. What went in is what the cash flow draws
# (IncomeStatement#invested_total): by its kind, so that a transfer the user took for a plain one stays
# out. Money coming back has no kind of its own and goes by the account it left.
class Reports::InvestmentTransfers < Reports::AssetTransfers
  TYPES = %w[Investment Crypto].freeze

  private
    def paying_types = %w[Depository CreditCard]

    def transactions
      # Counted as spending, they are in the expenses already.
      return family.transactions.none if family.investment_contributions_as_spending?

      family.transactions.where(kind: "investment_contribution")
        .or(family.transactions.where(id: other_halves(:inflow_transaction_id, :outflow_transaction_id, TYPES)))
    end

    # Not what the user left out of the statistics, nor the whole of a split payment beside its parts.
    def entries
      super.where(excluded: false)
    end
end
