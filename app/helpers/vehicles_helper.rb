module VehiclesHelper
  # In a number field the browser wants a point, whatever the language.
  def vehicle_rate_value(rate, locale: :en)
    number_with_precision(rate, precision: 2, strip_insignificant_zeros: true, locale: locale) if rate
  end

  def vehicle_payment_label(entry)
    [ I18n.l(entry.date, format: :long), entry.name, format_money(entry.amount_money), entry.account.name ].join(" · ")
  end
end
