# Lays weights out as a squarified treemap: rectangles whose areas are proportional to the
# weights and whose sides are as close to each other as they get. Everything is in percent of
# the box, so the page draws it with plain links and no JavaScript.
class Reports::Treemap
  Tile = Data.define(:item, :x, :y, :width, :height)

  # `items`: [ item, weight ] pairs, the largest first. `aspect`: width of the box over its height.
  def initialize(items, aspect: 1.2)
    @items = items.select { |_, weight| weight.positive? }
    @aspect = aspect.to_f
  end

  def tiles
    total = @items.sum { |_, weight| weight }.to_f
    return [] if total.zero?

    rest = @items.map { |item, weight| [ item, weight / total * @aspect ] }
    x = y = 0.0
    tiles = []

    while rest.any?
      width, height = @aspect - x, 1.0 - y
      side = [ width, height ].min
      count = row_size(rest, side)
      row = rest.shift(count)
      depth = row.sum(&:last) / side
      offset = 0.0

      row.each do |item, area|
        length = area / depth
        tiles << if width >= height
          tile(item, x, y + offset, depth, length)
        else
          tile(item, x + offset, y, length, depth)
        end
        offset += length
      end

      width >= height ? x += depth : y += depth
    end

    tiles
  end

  private
    # How many of the next areas share a row: as many as keep improving its worst proportion.
    def row_size(areas, side)
      (1...areas.size).find { |n| worst(areas.first(n + 1), side) > worst(areas.first(n), side) } || areas.size
    end

    def worst(row, side)
      depth = row.sum(&:last) / side
      row.map { |_, area| (area / depth).then { |length| [ length / depth, depth / length ].max } }.max
    end

    def tile(item, x, y, width, height)
      Tile.new(item: item, x: percent(x / @aspect), y: percent(y), width: percent(width / @aspect), height: percent(height))
    end

    def percent(share) = (share * 100).round(2)
end
