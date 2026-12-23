require "application_system_test_case"

class CategorySidesTest < ApplicationSystemTestCase
  setup do
    sign_in @user = users(:family_admin)
    @account = accounts(:depository)
    Entry.delete_all
    @cafe, @pay = { "Cafe" => 5, "Pay" => -100 }.map do |name, amount|
      category = @user.family.categories.create!(name: name, color: "#2563eb", lucide_icon: "shapes")
      add name, amount, category
      category
    end
  end

  test "the form of a new operation arranges categories by the type and follows one of income" do
    visit new_transaction_url
    open_menu
    assert_equal %w[Cafe Pay], names
    assert_selector "[data-category-select-target='sideHeading']", text: "INCOME CATEGORIES"
    fill_in "Search categories", with: "caf"
    assert_no_selector "[data-category-select-target='sideHeading']"
    fill_in "Search categories", with: ""
    find("[role='option']", text: "Pay").click

    assert_selector "[aria-current='true']", text: "Income"
    open_menu
    assert_equal %w[Pay Cafe], names
    assert_selector "[data-category-select-target='sideHeading']", text: "EXPENSE CATEGORIES"

    find("[role='option']", text: "Cafe").click
    assert_selector "[aria-current='true']", text: "Expense"
    open_menu
    assert_equal %w[Cafe Pay], names
  end

  test "a category of transfers stands last, under a heading of its own" do
    moved = @user.family.categories.create!(name: "Moved", color: "#2563eb", lucide_icon: "shapes")
    @account.entries.create!(name: "x", date: Date.current, amount: 5, currency: "USD", entryable: Transaction.new(category: moved, kind: "investment_contribution"))
    visit new_transaction_url

    { "Expense" => %w[Cafe Pay Moved], "Income" => %w[Pay Cafe Moved] }.each do |type, order|
      click_on type
      open_menu
      assert_equal order, names(*order)
      assert_equal "TRANSFER CATEGORIES", all("[data-category-select-target='sideHeading']").last.text
      find("[data-category-select-target='button']").click
    end
  end

  test "a type chosen by hand stays, so a refund can be entered" do
    visit new_transaction_url
    click_on "Income"
    pick "Cafe"
    assert_selector "[aria-current='true']", text: "Income"

    click_on "Expense"
    pick "Pay"
    assert_selector "[aria-current='true']", text: "Expense"
  end

  test "a past name of income switches the type, another name takes that back" do
    visit new_transaction_url
    { "Pay" => "Income", "Cafe" => "Expense" }.each do |name, type|
      fill_in "entry_name", with: name
      find(".hw-combobox [role='option']", text: name).click
      assert_selector "[aria-current='true']", text: type
    end
  end

  test "in a recorded operation a category never changes the type, the type arranges categories" do
    entry = add("Lunch", 7, nil)
    visit transactions_url
    page.execute_script "document.querySelector('turbo-frame#drawer').src = '#{transaction_url(entry)}'"

    within "turbo-frame#drawer" do
      open_menu
      assert_equal %w[Cafe Pay], names
      find("[role='option']", text: "Pay").click
      assert_field "entry[nature]", with: "outflow"
    end
    assert_selector "##{ActionView::RecordIdentifier.dom_id(entry)}", text: "Pay"
    assert_equal [ 7, @pay ], [ entry.reload.amount, entry.transaction.category ]

    within "turbo-frame#drawer" do
      select "Income", from: "entry[nature]"
      open_menu
      assert_equal %w[Pay Cafe], names
    end
  end

  private
    def pick(name)
      open_menu
      find("[data-category-select-target='option']", text: name).click
    end

    def open_menu
      find("[data-controller='category-select'] button[aria-haspopup='listbox']").click
    end

    def names(*wanted)
      assert_selector "[data-category-select-target='option']"
      all("[data-category-select-target='option']").map { |option| option["data-category-name"] } & (wanted.presence || %w[Cafe Pay])
    end

    def add(name, amount, category)
      @account.entries.create!(name: name, date: Date.current, amount: amount, currency: "USD", entryable: Transaction.new(category: category))
    end
end
