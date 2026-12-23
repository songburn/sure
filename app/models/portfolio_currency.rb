# The currency a user reads their investments in: the Portfolio page and the charts of investment
# accounts. The home page and Reports stay in the family's currency.
class PortfolioCurrency
  PREFERENCE = "portfolio_currency".freeze
  CODES = %w[PLN EUR USD].freeze
  ACCOUNT_TYPES = %w[Investment Crypto].freeze

  class << self
    def options(family)
      [ family.primary_currency_code, *CODES ].uniq
    end

    # What the user picked, or nil: the portfolio is then in the family's currency and each account
    # in its own.
    def chosen_by(user)
      code = user&.preferences&.dig(PREFERENCE)
      code if code && options(user.family).include?(code)
    end

    def choose(user, code)
      return unless options(user.family).include?(code)
      return if chosen_by(user) == code

      user.with_locked_preferences { |preferences| preferences[PREFERENCE] = code }
      PortfolioCurrencyRatesJob.perform_later(user.family)
    end

    # The rates the picked currencies need on top of what the accounts themselves do, as
    # { [ from, to ] => first date }, over all families or one.
    def rate_pairs(users: User.all)
      users.where("users.preferences ->> ? IS NOT NULL", PREFERENCE).includes(:family).each_with_object({}) do |user, pairs|
        next unless (target = chosen_by(user))

        first_dates(user.family).each do |source, date|
          next if source == target

          pairs[[ source, target ]] = [ pairs[[ source, target ]], date ].compact.min
        end
      end
    end

    private
      def first_dates(family)
        family.accounts.where(accountable_type: ACCOUNT_TYPES).joins(:entries).group(:currency).minimum("entries.date")
      end
  end
end
