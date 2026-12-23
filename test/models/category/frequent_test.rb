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

  test "old operations, transfers and those without a category do not count" do
    add(@cafe, 5, date: 100.days.ago.to_date)
    add(@shop, 5, kind: "funds_movement")
    add(nil, 5)

    assert_empty Category::Frequent.new(@user).for("outflow")
  end

  private
    def add(category, amount, date: Date.current, kind: "standard")
      @account.entries.create!(name: "x", date: date, amount: amount, currency: "USD", entryable: Transaction.new(category: category, kind: kind))
    end
end
