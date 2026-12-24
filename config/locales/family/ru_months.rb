# A month on its own stands in the nominative in Russian: «декабрь 2026», not «декабря 2026»,
# which only fits after a day. The YAML formats have one set of month names, so these are procs.
names = %w[январь февраль март апрель май июнь июль август сентябрь октябрь ноябрь декабрь]
short_names = %w[янв. февр. март апр. май июнь июль авг. сент. окт. нояб. дек.]

{
  ru: {
    date: {
      formats: {
        month_year: ->(date, **) { "#{names[date.month - 1]} %Y" },
        short_month_year: ->(date, **) { "#{short_names[date.month - 1]} %Y" },
        full_month_alone: ->(date, **) { names[date.month - 1] },
        month_alone: ->(date, **) { short_names[date.month - 1] }
      }
    }
  }
}
