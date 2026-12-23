require "test_helper"

class Reports::TreemapTest < ActiveSupport::TestCase
  test "areas are proportional to the weights and fill the box" do
    tiles = Reports::Treemap.new([ [ :a, 60 ], [ :b, 25 ], [ :c, 10 ], [ :d, 5 ] ]).tiles

    assert_equal %i[a b c d], tiles.map(&:item)
    { a: 60, b: 25, c: 10, d: 5 }.each_with_index do |(_, share), index|
      assert_in_delta share, tiles[index].width * tiles[index].height / 100, 0.1
    end
    tiles.each do |tile|
      assert_operator tile.x + tile.width, :<=, 100.05
      assert_operator tile.y + tile.height, :<=, 100.05
    end
  end

  test "tiles don't overlap" do
    tiles = Reports::Treemap.new([ 40, 20, 15, 10, 8, 4, 3 ].map { |weight| [ weight, weight ] }).tiles

    tiles.combination(2).each do |one, other|
      apart = one.x + one.width <= other.x + 0.05 || other.x + other.width <= one.x + 0.05 ||
              one.y + one.height <= other.y + 0.05 || other.y + other.height <= one.y + 0.05
      assert apart, "#{one.item} overlaps #{other.item}"
    end
  end

  test "nothing to draw without positive weights" do
    assert_empty Reports::Treemap.new([]).tiles
    assert_empty Reports::Treemap.new([ [ :a, 0 ] ]).tiles
  end
end
