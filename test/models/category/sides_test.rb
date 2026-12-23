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

  test "a category without operations has no side" do
    assert_nil side(@clothes)
  end

  test "a category only transfers use is for transfers, spending or income outweighs them" do
    2.times { add(@clothes, 5, kind: "investment_contribution") }
    assert_equal "transfer", side(@clothes)

    add(@clothes, 5)
    assert_equal "outflow", side(@clothes)
  end

  test "as much spent as received tells nothing, whatever the transfers" do
    [ 5, -5 ].each { |amount| add(@clothes, amount) }
    3.times { add(@clothes, 5, kind: "loan_payment") }

    assert_nil side(@clothes)
  end

  test "a subcategory only transfers use stays with a parent of spending" do
    shoes = category("Shoes", parent: @clothes)
    add(@clothes, 5)
    add(shoes, 5, kind: "loan_payment")

    assert_equal "outflow", side(shoes)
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

  test "groups by side, the given one first and with the unused ones" do
    moved, unused = category("Moved"), category("Unused")
    add(@clothes, 5)
    add(@pay, -5)
    add(moved, 5, kind: "investment_contribution")
    groups = Category::Group.for([ @clothes, moved, @pay, unused ])
    names = ->(side) { Category::Sides.new(@family).arrange(groups, side).map { |key, part| [ key, part.map(&:name) ] } }

    assert_equal [ [ "outflow", %w[Clothes Unused] ], [ "inflow", %w[Pay] ], [ "transfer", %w[Moved] ] ], names["outflow"]
    assert_equal [ [ "inflow", %w[Pay Unused] ], [ "outflow", %w[Clothes] ], [ "transfer", %w[Moved] ] ], names["inflow"]
  end

  test "categories of a side, the most used first" do
    shoes = category("Shoes", parent: @clothes)
    2.times { add(shoes, 5) }

    assert_equal [ shoes, @clothes ], Category::Sides.new(@family).categories_of("outflow")
    assert_empty Category::Sides.new(@family).categories_of("inflow")
  end

  test "a group counts for both sides when a subcategory has its own" do
    gifts = category("Gifts", parent: @clothes)
    2.times { add(@clothes, 5) }
    add(gifts, -5)
    groups = Category::Group.for([ @clothes, gifts ])

    %w[outflow inflow].each do |nature|
      assert_equal groups, Category::Sides.new(@family).arrange(groups, nature)[nature]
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
