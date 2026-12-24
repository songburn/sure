module TransactionPeriodsHelper
  # @param period [Transaction::ListPeriod]
  # @return [String] what the period is called over the list: "декабрь 2026"
  def transaction_period_label(period)
    from, to = period.start_date, period.end_date

    case period.type
    when :all_time then t("transactions.period.all_time")
    when :monthly then l(from, format: :month_year)
    when :quarterly then t("reports.index.period_label.quarterly", quarter: from.quarter, year: from.year)
    when :yearly then from.year.to_s
    else custom_transaction_period_label(from, to)
    end
  end

  # The transactions page for a period, with the filters and page size kept.
  # @param filters [Hash] search filters without dates
  def transactions_period_path(period, filters: {}, **options)
    transactions_path({
      q: filters.merge(period.to_filters).presence,
      period: ("all_time" if period.all_time?),
      per_page: params[:per_page].presence,
      **options
    }.compact)
  end

  # The same as fields of a form.
  def transactions_period_fields(period)
    return hidden_field_tag(:period, "all_time", id: nil) if period.all_time?

    transaction_filter_fields(period.to_filters)
  end

  # Search filters as hidden fields, for a form that has no controls for them.
  def transaction_filter_fields(filters)
    fields = filters.flat_map do |key, value|
      if value.is_a?(Array)
        value.map { |item| hidden_field_tag("q[#{key}][]", item, id: nil) }
      else
        hidden_field_tag("q[#{key}]", value, id: nil)
      end
    end
    safe_join(fields)
  end

  # Filters that have a chip. The search has its own field, which shows it.
  def transaction_filter_chips(filters)
    filters.except("search", "amount_operator", "active_accounts_only")
  end

  def transaction_filter_count(filters)
    transaction_filter_chips(filters).values.sum { |value| Array(value).size }
  end

  private
    def custom_transaction_period_label(from, to)
      return t("transactions.period.since", date: l(from, format: :long)) unless to
      return t("transactions.period.until", date: l(to, format: :long)) unless from

      if from == from.beginning_of_month && to == to.end_of_month
        return "#{l(from, format: :short_month_year)} – #{l(to, format: :short_month_year)}"
      end

      start = l(from, format: :short)
      start = "#{start} #{from.year}" unless from.year == to.year
      "#{start} – #{l(to, format: :short)} #{to.year}"
    end
end
