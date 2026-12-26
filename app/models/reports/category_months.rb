# How the spending of one category went month by month, split into its subcategories: the stacked
# columns inside an open category of the report's list.
#
# `group` is a row of the report's breakdown (ReportsController#build_transactions_breakdown), whose
# `:months` hold the same amounts its `:total` adds up, so the columns always sum to the list.
class Reports::CategoryMonths
  # Subcategories share the category's colour and are told apart by its shade. The eye keeps about
  # this many apart; the smaller ones are one grey segment.
  SHADES = 5
  PALEST = 0.3
  MAX_TICKS = 3

  # `item` is the subcategory's row, nil for what was booked on the category itself.
  Part = Data.define(:item, :values, :color) do
    def total
      values.sum
    end
  end

  # A piece of a column, in percent of the chart's height.
  Segment = Data.define(:color, :bottom, :height, :last)

  attr_reader :columns, :parts

  def initialize(group, columns)
    @group = group
    @columns = columns.to_a
    @yearly = columns.yearly
    @parts = build_parts
  end

  def yearly?
    @yearly
  end

  def split?
    parts.many? || parts.first&.item.present?
  end

  def totals
    @totals ||= values_of(@group)
  end

  # Of the finished months only: the current one would pull it down.
  def average
    whole = totals.zip(columns).filter_map { |total, column| total if column.whole }
    whole.sum / whole.size if whole.many?
  end

  # What a part is of its column, or of the whole period without one.
  def share(part, index = nil)
    total, value = index ? [ totals[index], part.values[index] ] : [ totals.sum, part.total ]
    total.positive? ? (value / total * 100).to_f : 0
  end

  # Round amounts for the grid lines, zero among them.
  def ticks
    step = tick_step
    ((bottom / step).ceil..(top / step).floor).map { |count| count * step }
  end

  # Where an amount stands, in percent of the chart's height from below.
  def position(amount)
    ((amount - bottom) / (top - bottom) * 100).to_f.round(2)
  end

  # A month with more money back than spent goes below zero.
  def segments(index)
    amounts = parts.group_by(&:color).transform_values { |same| same.sum { |part| part.values[index] } }
    %i[positive? negative?].flat_map do |side|
      stacked = 0
      drawn = amounts.select { |_color, amount| amount.public_send(side) }.to_a
      drawn.map.with_index(1) do |(color, amount), count|
        from, stacked = stacked, stacked + amount
        low, high = [ position(from), position(stacked) ].minmax
        Segment.new(color: color, bottom: low, height: (high - low).round(2), last: side == :positive? && count == drawn.size)
      end
    end
  end

  private
    def build_parts
      subcategories = @group[:subcategories].map { |item| [ item, values_of(item) ] }
      own = subcategories.reduce(totals) { |rest, (_item, values)| rest.zip(values).map { |amount, part| amount - part } }
      subcategories << [ nil, own ] if subcategories.empty? || own.any?(&:nonzero?)

      ordered = subcategories.sort_by { |_item, values| -values.sum }
      shades = [ ordered.size, SHADES ].min
      ordered.map.with_index { |(item, values), index| Part.new(item: item, values: values, color: color(index, shades)) }
    end

    def color(index, shades)
      return "var(--color-gray-400)" if index >= SHADES
      return @group[:category_color] if index.zero?

      # Even steps to the eye: each shade keeps the same share of the one before it.
      strength = (100 * PALEST**(index.to_f / (shades - 1))).round
      "color-mix(in oklab, #{@group[:category_color]} #{strength}%, var(--color-container-inset))"
    end

    def values_of(item)
      columns.map { |column| item[:months].sum { |month, amount| column.cover?(month) ? amount : 0 }.to_d }
    end

    def top
      @top ||= stacked_heights(:positive?).max.then { |height| height.zero? && bottom.zero? ? 1.to_d : height }
    end

    def bottom
      @bottom ||= stacked_heights(:negative?).min
    end

    def stacked_heights(side)
      columns.each_index.map { |index| parts.sum { |part| part.values[index].public_send(side) ? part.values[index] : 0 }.to_d }
    end

    def tick_step
      rough = (top - bottom) / MAX_TICKS
      magnitude = 10.to_d**Math.log10(rough).floor
      [ 1, 2, 5, 10 ].map { |factor| factor * magnitude }.find { |step| step >= rough }
    end
end
