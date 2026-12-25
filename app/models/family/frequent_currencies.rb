# The currencies worth offering first: the family's own, those of the user's latest operations and of
# their accounts, then the ones most people deal with.
class Family::FrequentCurrencies
  PERIOD = 90.days
  COMMON = %w[USD EUR GBP].freeze

  def initialize(family, user: nil)
    @family = family
    @accounts = Account.visible.where(id: (user ? user.accessible_accounts : family.accounts).select(:id))
  end

  def codes
    [ @family.primary_currency_code, *used_lately, *of_accounts, *COMMON ].uniq
  end

  private
    def used_lately
      by_count Entry.where(account_id: @accounts.select(:id), date: PERIOD.ago.to_date..)
    end

    def of_accounts
      by_count @accounts
    end

    def by_count(records)
      records.group(:currency).order(Arel.sql("COUNT(*) DESC, currency")).pluck(:currency)
    end
end
