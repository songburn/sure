module PeriodSelectionsHelper
  # A page showing the given period, with the rest of its address kept.
  # @param url [String] the page's path, without a query string
  def period_selection_path(url, selection, extra_params = {})
    "#{url}?#{extra_params.to_h.symbolize_keys.merge(selection.to_params).to_query}"
  end

  # The picker of the same page turned to another date's year or decade.
  def period_picker_path(url, selection, extra_params, date)
    "#{url}?#{extra_params.to_h.symbolize_keys.merge(selection.to_params, picker_date: date.iso8601).to_query}"
  end

  # Nested params as hidden fields: { q: { search: "a" } } becomes q[search]=a.
  def period_selection_fields(params)
    fields = params.to_query.split("&").map do |pair|
      name, value = pair.split("=", 2).map { |part| CGI.unescape(part) }
      hidden_field_tag(name, value, id: nil)
    end
    safe_join(fields)
  end

  # What the picker offers around a date, as [ label, first day ] pairs.
  def period_picker_options(selection, date)
    case selection.type
    when :monthly
      (1..12).map { |month| Date.new(date.year, month) }.map { |start| [ l(start, format: :month_alone), start ] }
    when :quarterly
      (0..3).map { |index| Date.new(date.year, index * 3 + 1) }
        .map { |start| [ t("reports.index.period_picker.quarter", quarter: start.quarter, year: start.year), start ] }
    when :ytd
      decade = date.year / 10 * 10
      (decade..[ decade + 9, Date.current.year ].min).map { |year| [ year.to_s, Date.new(year) ] }
    end
  end
end
