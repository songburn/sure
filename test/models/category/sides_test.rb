require "test_helper"

class Category::SidesTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    Entry.delete_all
    @clothes = category("Clothes")
    @pay = category("Pay")
  end

  test "most operations tell the side, so a refund or a slip does not move a category" do
    3.times { add(@clothes, 5) }
    add(@clothes, -5)
    2.times { add(@pay, -100) }
    add(@pay, 100)

    assert_equal [ "outflow", "inflow" ], [ side(@clothes), side(@pay) ]
  end

  test "a category without operations has no side, transfers do not count" do
    add(@clothes, 5, kind: "funds_movement")

    assert_nil side(@clothes)
  end

  test "a subcategory without operations goes with its parent, a parent with its subcategories" do
    shoes = category("Shoes", parent: @clothes)
    hats = category("Hats", parent: @clothes)
    add(shoes, 5)

    assert_equal [ "outflow" ] * 3, [ @clothes, shoes, hats ].map { |category| side(category) }
  end

  test "as many of one as of the other leave it to the parent" do
    shoes = category("Shoes", parent: @clothes)
    2.times { add(@clothes, 5) }
    add(shoes, 5)
    add(shoes, -5)

    assert_equal "outflow", side(shoes)
  end

  test "groups split by the side, an unused one is in the first part of both" do
    unused = category("Unused")
    add(@clothes, 5)
    add(@pay, -5)
    groups = Category::Group.for([ @clothes, @pay, unused ])
    names = ->(nature) { Category::Sides.new(@family).split(groups, nature).map { |part| part.map(&:name) } }

    assert_equal [ %w[Clothes Unused], %w[Pay] ], names["outflow"]
    assert_equal [ %w[Pay Unused], %w[Clothes] ], names["inflow"]
  end

  test "a group counts for both sides when a subcategory has its own" do
    gifts = category("Gifts", parent: @clothes)
    2.times { add(@clothes, 5) }
    add(gifts, -5)
    groups = Category::Group.for([ @clothes, gifts ])

    %w[outflow inflow].each do |nature|
      assert_empty Category::Sides.new(@family).split(groups, nature).last
    end
  end

  private
    def side(category) = Category::Sides.new(@family).of(category)

    def category(name, parent: nil)
      @family.categories.create!(name: name, color: "#ffffff", lucide_icon: "shapes", parent: parent)
    end

    def add(category, amount, kind: "standard")
      @account.entries.create!(name: "x", date: Date.current, amount: amount, currency: "USD", entryable: Transaction.new(category: category, kind: kind))
    end
end
