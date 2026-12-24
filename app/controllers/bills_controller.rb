class BillsController < ApplicationController
  include RecurringFeatureGuardable

  before_action :ensure_recurring_enabled

  # A month of payments by default, every regular one, or the income plan.
  def index
    # An upgraded instance can arrive with series but no occurrence rows,
    # because nothing under the old build ever materialized them. One inline,
    # idempotent generation covers every view. The cache is a cost gate, not
    # correctness -- the none? probe stays authoritative; the guard only stops
    # an all-ended-series family from re-running generation on every GET.
    cache_key = "bills:materialized:#{Current.family.id}"
    if Current.family.recurring_occurrences.none? && !Rails.cache.read(cache_key)
      materialize_missing_occurrences
      Rails.cache.write(cache_key, true, expires_in: 12.hours)
    end

    if params[:view] == "paycheck"
      load_paycheck_plan
      render :paycheck
      return
    end

    @regular = Bills::RegularList.new(Current.user)
    # Fresh detections wait for a yes or a no on the page they belong to.
    @found_series = accessible_suggested_series.includes(:merchant).order(next_expected_date: :asc).load

    # "subscriptions" was a tab once; links to it are still around.
    if params[:view].in?(%w[all subscriptions])
      render :regular
    else
      @month = Bills::MonthList.new(Current.user, month: params[:month])
      @has_transaction_history = Current.family.entries.where(entryable_type: "Transaction").exists?
      render :month
    end
  end

  # One-click detection for a page with nothing on it: run the full pipeline
  # and land back here, where the review strip presents anything found. The
  # flash counts only rows this run created and this user can see -- the
  # pattern total would count refreshes of series that already exist.
  def detect
    before_ids = accessible_suggested_series.pluck(:id)
    # backfill: user-triggered detection always reconstructs history (the
    # backfiller is idempotent). nil means another run holds the family lock.
    result = RecurringTransaction::Pipeline.new(Current.family).run_with_lock!(backfill: true)

    flash[:notice] =
      if result.nil?
        t(".already_running")
      else
        found = accessible_suggested_series.where.not(id: before_ids).count
        found.positive? ? t(".found", count: found) : t(".none_found")
      end

    redirect_to bills_path
  end

  # Revocation for the iCal feed: every previously shared URL stops working.
  def reset_feed_token
    Current.family.reset_bills_feed_token!
    flash[:notice] = t(".done")
    redirect_to bills_path
  end

  # One bill's complete story: current state, history, what is coming, cost.
  # It lives in the drawer, the way a transaction or a budget category does.
  def show
    @series = Current.family.recurring_transactions
                     .accessible_by(Current.user)
                     .includes(merchant: { logo_attachment: :blob })
                     .find(params[:id])

    # Outside a frame (a new tab, a pasted link, a notification) there is
    # nothing to open the drawer into, so the month renders around it and
    # the layout's drawer frame loads the bill. A redirect back to this same
    # URL (Pause on any drawer opened since) refreshes the list, not the bill.
    unless turbo_frame_request?
      unless came_from?(request.path)
        @drawer_src = bill_path(@series, display: "drawer", occurrence: params[:occurrence].presence)
      end
      index
      return
    end

    # The deep part loads into a lazy frame inside the drawer, so opening a
    # bill costs no more than its summary, and the aggregates behind the chart
    # and the per-year totals run only once it is scrolled to.
    if params[:display] == "history"
      @history = @series.recurring_occurrences.closed.order(due_on: :desc).limit(12).includes(allocations: :entry)
      @upcoming = @series.schedule.occurrences_between(Date.current + 1, Date.current + 400).first(3)
      @analytics = paid_analytics
      load_deep_extras
      render :history, layout: false
      return
    end

    # The drawer names the cycle its row was opened from; anything else asks
    # the series. Looked up through the series, so an id from another bill
    # resolves to nothing rather than to someone else's occurrence.
    @current_occurrence =
      if params[:occurrence].present?
        @series.recurring_occurrences.find_by(id: params[:occurrence]) || @series.current_occurrence
      else
        @series.current_occurrence
      end

    # A pending suggestion is the one thing that changes what the drawer
    # should offer, so it is worth the one query.
    @drawer_suggestion = @current_occurrence&.allocations&.suggested&.first

    # The summary's verb only reaches the cycle the drawer is scoped to. When
    # that is the next open cycle, a past payment still needs a route in, so
    # name the most recent settled cycle for the secondary action. Allocations
    # are required: a paid row with none has nothing to unlink or review.
    @latest_paid_occurrence = @series.recurring_occurrences
                                     .paid
                                     .where(id: RecurringAllocation.confirmed.select(:recurring_occurrence_id))
                                     .order(due_on: :desc)
                                     .first

    render :drawer, layout: false
  end

  private
    # The plan plus the income facts the page states alongside it. One planner
    # instance answers both, so the income list and the periods always agree.
    def load_paycheck_plan
      planner = RecurringTransaction::PaycheckPlanner.new(Current.family, user: Current.user)
      # An empty plan (no periods to spread anything across) renders as no plan.
      @plan = planner.plan.presence
      @plan_unconvertible = planner.unconvertible_count

      @income_series = Current.family.recurring_transactions
                              .accessible_by(Current.user)
                              .where(bill_type: :income)
                              .where.not(status: %i[suggested ended])
                              .order(:name)
                              .to_a
      @next_income_by_series = planner.next_income_by_series

      # The next income EVENT, which is not the same fact as any one series'
      # next payday: two sources can land on the same day.
      arrivals = @next_income_by_series.values
      first_arrival = arrivals.min_by(&:due_on)
      if first_arrival
        same_day = arrivals.select { |occurrence| occurrence.due_on == first_arrival.due_on }
        total, unconvertible = total_of(same_day) { |occurrence| occurrence.resolved_expected_amount_money }
        @next_income = { date: first_arrival.due_on, occurrences: same_day, total: total, unconvertible: unconvertible }
      end

      @income_needs_attention = @income_series.any? { |series| !paycheck_income_plans?(series) }
    end

    # Only active, manually declared income defines paydays.
    def paycheck_income_plans?(series)
      series.active? && series.manual?
    end
    helper_method :paycheck_income_plans?

    # What each settled cycle actually cost. The frozen `expected_amount` is an
    # estimate, so reading it here would report averages of estimates beside the
    # per-year totals, which are sums of real payments.
    def paid_analytics
      paid_amounts = RecurringAllocation.confirmed
                                        .joins(:recurring_occurrence)
                                        .where(recurring_occurrences: {
                                                 recurring_transaction_id: @series.id,
                                                 status: "paid"
                                               })
                                        .group(:recurring_occurrence_id)
                                        .sum(:allocated_amount)
                                        .values
      return if paid_amounts.empty?

      {
        average: Money.new(paid_amounts.sum / paid_amounts.size, @series.currency),
        lowest: Money.new(paid_amounts.min, @series.currency),
        highest: Money.new(paid_amounts.max, @series.currency),
        annualized: @series.monthly_equivalent_amount * 12,
        ytd: Money.new(ytd_paid_total, @series.currency)
      }
    end

    # The bill's financial story: a year of payments by month, per-year totals,
    # and where the money last came from. Three grouped aggregates, which is
    # why they no longer run every time a row is opened.
    def load_deep_extras
      confirmed = confirmed_allocations

      window_start = 11.months.ago.beginning_of_month.to_date
      by_month = confirmed
        .where("recurring_occurrences.due_on >= ?", window_start)
        .group(Arel.sql("date_trunc('month', recurring_occurrences.due_on)"))
        .sum(:allocated_amount)
        .transform_keys(&:to_date)

      @payment_history = (0..11).map do |offset|
        month = (window_start + offset.months)
        [ month, by_month.fetch(month, 0) ]
      end

      totals = confirmed.group(Arel.sql("date_trunc('year', recurring_occurrences.due_on)")).sum(:allocated_amount)
      counts = confirmed.group(Arel.sql("date_trunc('year', recurring_occurrences.due_on)")).count
      @yearly_metrics = totals.map do |year, total|
        count = counts.fetch(year, 1)
        { year: year.to_date.year, total: Money.new(total, @series.currency), average: Money.new(total / count, @series.currency) }
      end.sort_by { |row| -row[:year] }.first(4)

      last_allocation = confirmed.where.not(entry_id: nil).includes(entry: :account).order(paid_on: :desc, created_at: :desc).first
      @last_account = last_allocation&.entry&.account
    end

    def confirmed_allocations
      RecurringAllocation.confirmed
        .joins(:recurring_occurrence)
        .where(recurring_occurrences: { recurring_transaction_id: @series.id })
    end

    def ytd_paid_total
      RecurringAllocation.confirmed
                         .joins(:recurring_occurrence)
                         .where(recurring_occurrences: { recurring_transaction_id: @series.id })
                         .where("recurring_allocations.paid_on >= ?", Date.current.beginning_of_year)
                         .sum(:allocated_amount)
    end

    # Income suggestions are reviewed in Settings -> Recurring, so detect's
    # count leaves them out too.
    def accessible_suggested_series
      Current.family.recurring_transactions
             .accessible_by(Current.user)
             .suggested
             .not_typed_income
    end

    # Family-wide, not user-scoped: occurrence materialization is the same
    # machinery the sync job runs, and a partial per-user generation would
    # leave the family half-materialized forever.
    def materialize_missing_occurrences
      Current.family.recurring_transactions.active.find_each do |series|
        RecurringTransaction::OccurrenceGenerator.new(series).generate!
      end
    end

    # Converted into the family currency because the headline answers "how
    # much do I owe", which is one number. A pair with no rate is left out
    # and counted rather than silently understating the total. Returns
    # [total, unconvertible_count] so each caller keeps its own count.
    def total_of(occurrences, &value_of)
      return [ nil, 0 ] if occurrences.empty?

      target = Current.family.currency
      unconvertible = 0

      total = occurrences.reduce(Money.new(0, target)) do |sum, occurrence|
        begin
          sum + value_of.call(occurrence).exchange_to(target)
        rescue Money::ConversionError
          unconvertible += 1
          sum
        end
      end

      [ total, unconvertible ]
    end
end
