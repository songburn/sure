require "test_helper"

class Reports::CategoryOverviewTest < ActiveSupport::TestCase
  Row = Data.define(:category, :change, :ratio)
  Comparison = Data.define(:rows, :normal_total, :comparable, :in_progress) do
    def comparable? = comparable
    def in_progress? = in_progress
  end

  test "the map holds main expense categories, small ones in one tile" do
    items = overview(food: 500, home: 480, pets: 10, fun: 10).tiles.map(&:item)

    assert_equal %w[food home], items.first(2).pluck(:category_name)
    assert_equal Reports::CategoryOverview::Rest.new(count: 2, total: 20), items.last
  end

  test "a single small category keeps its name" do
    assert_equal %w[food pets], overview(food: 990, pets: 10).tiles.map { |tile| tile.item[:category_name] }
  end

  test "income isn't on the map" do
    groups = [ group("salary", 900).merge(type: "income"), group("food", 100) ]

    assert_equal %w[food], Reports::CategoryOverview.new(groups: groups).tiles.map { |tile| tile.item[:category_name] }
  end

  test "only a change worth a remark is one" do
    category = Struct.new(:id)
    rows = [
      Row.new(category: category.new("food"), change: 200, ratio: 0.4),
      Row.new(category: category.new("home"), change: 40, ratio: 0.08),
      Row.new(category: category.new("pets"), change: 5, ratio: 1.0),
      Row.new(category: category.new("fun"), change: -90, ratio: -0.5),
      Row.new(category: category.new(nil), change: 50, ratio: nil)
    ]
    subject = overview(comparison: comparison(rows), food: 500, home: 480, pets: 10, fun: 10)

    assert_equal [ 200, nil, nil, -90, 50 ], [ "food", "home", "pets", "fun", :uncategorized ].map { |id| subject.notable_change(id) }
    assert_equal 700, subject.normal_total
  end

  test "without enough history nothing is compared" do
    rows = [ Row.new(category: Struct.new(:id).new("food"), change: 200, ratio: 0.4) ]
    subject = overview(comparison: comparison(rows, comparable: false), food: 500)

    assert_nil subject.notable_change("food")
    assert_nil subject.normal_total
  end

  private
    def overview(comparison: nil, **totals)
      Reports::CategoryOverview.new(groups: totals.map { |name, total| group(name.to_s, total) }, comparison: comparison)
    end

    def group(name, total) = { type: "expense", category_id: name, category_name: name, total: total }

    def comparison(rows, comparable: true)
      Comparison.new(rows: rows, normal_total: 700, comparable: comparable, in_progress: false)
    end
end
