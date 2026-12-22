require "test_helper"

class Family::HistoryCorrectionTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @family.update!(currency: "PLN", locale: "en")
    @account = @family.accounts.create!(name: "Pot", balance: 0, currency: "PLN", accountable: Depository.new)
    @home, @old_food, @cafe, @trip_food, @bikes, @transport, @lodging =
      [ "Home", "Groceries", "Lunch", "Food (travel)", "Bikes", "Transport", "Lodging" ].map { |name| category(name) }

    @bread = pay(20, "2025-01-10", @old_food)
    @lunch = pay(30, "2025-01-11", @cafe)
    @gelato = pay(15, "2025-05-02", @trip_food)
    @late_gelato = pay(16, "2025-07-02", @trip_food)
    @hotel = pay(500, "2025-03-01", @lodging)
    @rental = pay(40, "2025-02-01", @bikes)
    @helmet = pay(200, "2025-02-02", @bikes)
    @bus = pay(4, "2025-02-03", @transport)

    @plan = {
      "trips" => [ { "name" => "Rome", "starts_on" => "2025-05-01", "ends_on" => "2025-05-05",
                     "also" => [ { "date" => "2025-03-01", "amount" => 500 }, { "date" => "2025-03-02", "amount" => 1 } ] } ],
      "trip_categories" => [ "Food (travel)", "Lodging" ],
      "exceptions" => [ { "from" => [ "Bikes" ], "below" => 60, "to" => "Rental" } ],
      "categories" => {
        "Food" => { "Shops" => [ "Groceries" ], "Cafes" => [ "Lunch", "Food (travel)" ] },
        "Transport" => { "Public transport" => [ "Transport" ], "Rental" => [] },
        "Travel" => { "Lodging" => [ "Lodging" ] },
        "Sport" => { "Cycling" => [ "Bikes" ] }
      }
    }
  end

  test "a preview reports everything and changes nothing" do
    report = nil
    assert_no_difference [ -> { @family.categories.count }, -> { @family.trips.count }, -> { Tagging.count } ] do
      report = correction.preview
    end

    assert_equal @cafe, @lunch.transaction.reload.category
    assert_includes report.join("\n"), "TRIP “Rome”"
    assert_equal report, Family::HistoryCorrection.new(@family, @plan).apply!
  end

  test "gathers the trip before the travel categories go" do
    report = correction.apply!

    trip = @family.trips.sole
    assert_equal [ @gelato, @hotel ].map(&:entryable_id).sort, trip.tag.transactions.pluck(:id).sort
    assert_equal "Cafes", category_of(@gelato)
    assert report.any? { |line| line.include?("2025-03-02") && line.include?("skipped") }
  end

  test "moves transactions into the new categories and removes the emptied ones" do
    correction.apply!

    assert_equal [ "Shops", "Cafes", "Cafes", "Lodging", "Rental", "Cycling", "Public transport" ],
                 [ @bread, @lunch, @late_gelato, @hotel, @rental, @helmet, @bus ].map { |entry| category_of(entry) }
    assert_equal "Food", @bread.transaction.reload.category.parent.name
    assert_equal @old_food, @bread.transaction.category, "the first old category is renamed, not replaced"
    assert_empty @family.categories.where(name: [ "Groceries", "Lunch", "Food (travel)", "Bikes" ])
    assert @family.categories.exists?(@home.id), "a category the plan does not name stays"
  end

  test "rules and bills follow a merged category" do
    rule = @family.rules.build(name: "Gelato", resource_type: "transaction", active: true, effective_date: Date.current)
    rule.conditions.build(condition_type: "transaction_category", operator: "=", value: @trip_food.id)
    rule.actions.build(action_type: "set_transaction_category", value: @trip_food.id)
    rule.save!
    bill = @family.recurring_transactions.create!(account: @account, name: "Lunch club", amount: 30, currency: "PLN", expected_day_of_month: 1,
                                                  last_occurrence_date: "2025-01-01", next_expected_date: "2025-02-01", status: "active", category: @trip_food)
    correction.apply!

    assert_equal [ @cafe.id, @cafe.id ], [ rule.actions.first.reload.value, rule.conditions.first.reload.value ]
    assert_equal @cafe, bill.reload.category
  end

  test "names pick exceptions, whatever the case" do
    @lunch.update!(name: "BAKERY No 5")
    @plan["exceptions"] << { "from" => [ "Lunch" ], "names" => [ "bakery" ], "to" => "Shops" }
    correction.apply!

    assert_equal "Shops", category_of(@lunch)
  end

  test "a second run changes nothing more" do
    correction.apply!
    state = -> { [ @family.transactions.order(:id).pluck(:id, :category_id), @family.trips.count, Tagging.count ] }

    assert_no_changes(state) { Family::HistoryCorrection.new(@family, @plan).apply! }
  end

  test "an impossible plan saves nothing" do
    @plan["exceptions"].first["to"] = "Nowhere"

    assert_no_difference -> { @family.trips.count } do
      assert_raises(Family::HistoryCorrection::Error) { correction.apply! }
    end
  end

  private
    def correction = Family::HistoryCorrection.new(@family, @plan)

    def category(name) = @family.categories.create!(name: name, color: "#6471eb", lucide_icon: "shapes")

    def pay(amount, date, category)
      create_transaction(account: @account, amount: amount, date: date, currency: "PLN", category: category)
    end

    def category_of(entry) = entry.transaction.reload.category.name
end
