# Every regular payment with what it waits for next, and what they cost together. Income has a page
# of its own, the income plan.
class Bills::RegularList
  SORTS = %w[date amount].freeze

  attr_reader :sort

  def initialize(user, sort: nil)
    @user = user
    @family = user.family
    @sort = sort.presence_in(SORTS) || SORTS.first
  end

  # By date the late ones come first, then the nearest. By amount, the dearest: what one payment
  # costs, however often it comes.
  # @return [Array<Bills::NextPayment>]
  def payments
    @payments ||= current.map { |series| next_payments.fetch(series.id) }.sort_by do |payment|
      if sort == "amount"
        [ -converted(payment.amount), payment.series.display_name ]
      else
        [ payment.date ? 0 : 1, payment.date || Date.current, payment.series.display_name ]
      end
    end
  end

  def paused
    @paused ||= named(all_series.reject { |series| series.active? || series.ended? })
  end

  def finished
    @finished ||= named(all_series.select { |series| series.ended? || paid_off?(series) })
  end

  # Nothing current. What was finished or dismissed does not count.
  def none?
    payments.empty? && paused.empty?
  end

  # Transfers between own accounts are in the list but cost nothing.
  def monthly_total
    @monthly_total ||= Bills::Total.new(
      current.select { |series| payable_ids.include?(series.id) }.map(&:monthly_equivalent_amount),
      currency: family.currency
    )
  end

  def yearly
    monthly_total.money * 12
  end

  private
    attr_reader :user, :family

    def current
      @current ||= all_series.select { |series| series.active? && !paid_off?(series) }
    end

    def all_series
      @all_series ||= family.recurring_transactions
                            .accessible_by(user)
                            .where.not(status: :suggested)
                            .not_typed_income
                            .where("recurring_transactions.amount > 0")
                            .includes(:category, :merchant, :recurrence_rules, :recurring_price_changes)
                            .to_a
    end

    def next_payments
      @next_payments ||= Bills::NextPayment.for(all_series.select(&:active?), user: user)
    end

    # A single payment or an instalment plan with nothing left to pay stays active in the database.
    def paid_off?(series)
      series.active? && !series.ends_never? && next_payments.fetch(series.id).occurrence.nil?
    end

    def payable_ids
      @payable_ids ||= family.recurring_transactions.obligations(%w[CreditCard Loan]).pluck(:id).to_set
    end

    def named(series)
      series.sort_by(&:display_name)
    end

    def converted(money)
      money.exchange_to(family.currency).amount
    rescue Money::ConversionError
      0
    end
end
