module TripsHelper
  def trip_dates(trip)
    first = l(trip.starts_on, format: trip.starts_on.year == trip.ends_on.year ? :short : :short_with_year) if trip.starts_on != trip.ends_on

    [ first, l(trip.ends_on, format: :short_with_year) ].compact.join(" – ")
  end

  def trip_subline(trip)
    [ trip_dates(trip), trip.traveler&.display_name ].compact.join(" · ")
  end

  # Rows for reports/_category_name: main categories, each followed by its subcategories.
  def trip_category_rows(trip, summary)
    summary.categories.flat_map do |row|
      [ trip_category_row(trip, row, :category), *row.subcategories.map { |nested| trip_category_row(trip, nested, :subcategory) } ]
    end
  end

  private
    def trip_category_row(trip, row, level)
      {
        level: level,
        category_name: row.category.name,
        category_color: row.category.theme_color,
        category_icon: row.category.lucide_icon,
        count: row.count,
        total: row.total,
        href: transactions_path(q: { tags: [ trip.tag.filter_value ], categories: [ row.category.filter_value ] })
      }
    end
end
