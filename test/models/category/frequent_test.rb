require "test_helper"

class Category::FrequentTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @account = accounts(:depository)
    Entry.delete_all
    @cafe, @shop, @pay = %w[Cafe Shop Pay].map { |name| @user.family.categories.create!(name: name, color: "#ffffff", lucide_icon: "shapes") }
  end

  test "the most used come first, spending apart from income" do
    2.times { add(@cafe, 5) }
    3.times { add(@shop, 5) }
    add(@pay, -100)

    assert_equal [ @shop, @cafe ], Category::Frequent.new(@user).for("outflow")
    assert_equal [ @pay ], Category::Frequent.new(@user).for("inflow")
  end

  test "transfers and operations without a category do not count" do
    add(@shop, 5, kind: "funds_movement")
    add(nil, 5)

    assert_empty Category::Frequent.new(@user).for("outflow")
  end

  test "room left is filled with other categories of the side, those used long ago before the unused" do
    income = @user.family.categories.create!(name: "All pay", color: "#ffffff", lucide_icon: "shapes")
    @pay.update!(parent: income)
    bonus, unused = %w[Bonus Alimony].map { |name| @user.family.categories.create!(name: name, color: "#ffffff", lucide_icon: "shapes", parent: income) }
    add(@pay, -100)
    add(bonus, -5, date: 100.days.ago.to_date)
    add(@cafe, 5)

    assert_equal [ @pay, bonus, unused, income ].map(&:name), Category::Frequent.new(@user).for("inflow").map(&:name)
  end

  test "no more than a limit" do
    9.times { |index| add(@user.family.categories.create!(name: "C#{index}", color: "#ffffff", lucide_icon: "shapes"), 5, date: 100.days.ago.to_date) }
    add(@shop, 5)

    frequent = Category::Frequent.new(@user).for("outflow")
    assert_equal [ Category::Frequent::LIMIT, @shop ], [ frequent.size, frequent.first ]
  end

  private
    def add(category, amount, date: Date.current, kind: "standard")
      @account.entries.create!(name: "x", date: date, amount: amount, currency: "USD", entryable: Transaction.new(category: category, kind: kind))
    end
end
