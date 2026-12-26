require "test_helper"

class PhoneEntryFormTest < ActionDispatch::IntegrationTest
  IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148".freeze

  setup do
    sign_in @user = users(:family_admin)
    @account = accounts(:depository)
  end

  test "a phone gets the form ready on the page of operations, a computer does not" do
    get transactions_url, headers: phone
    assert_select "template [data-phone-entry-target='amount']"

    get transactions_url
    assert_select "[data-controller='phone-entry-launcher']", count: 0
  end

  test "a phone gets its own form, a computer keeps the usual one" do
    get new_transaction_url, headers: phone
    assert_select "#phone_entry_form"

    get new_transaction_url
    assert_select "#phone_entry_form", count: 0
    assert_select "#entry_name"
  end

  test "an operation without a name is called by its category and merchant" do
    category, merchant = categories(:food_and_drink), merchants(:netflix)

    assert_equal category.display_name, create_entry(category_id: category.id).name
    assert_equal "#{category.display_name} - #{merchant.name}", create_entry(category_id: category.id, merchant_id: merchant.id).name
  end

  test "an operation with neither is called an expense or an income" do
    assert_equal "Expense", create_entry.name
    income = create_entry(nature: "inflow")
    assert_equal [ "Income", -12 ], [ income.name, income.amount ]
  end

  test "a typed name stays, and a computer still has to give one" do
    assert_equal "Coffee", create_entry(name: "Coffee").name

    assert_no_difference "Entry.count" do
      post transactions_url, params: { entry: entry_params(name: "") }
    end
    assert_response :unprocessable_entity
  end

  test "a refused operation comes back in the phone's form, without the name nobody typed" do
    post transactions_url, params: { entry: entry_params(amount: "", name: "") }, headers: phone

    assert_response :unprocessable_entity
    assert_select "#phone_entry_form"
    assert_select "#phone_entry_name:not([value])"
  end

  test "a category of another family lends no name" do
    foreign = families(:empty).categories.create!(name: "Secret", color: "#ffffff", lucide_icon: "shapes")

    post transactions_url, params: { entry: entry_params(entryable_attributes: { category_id: foreign.id }) }, headers: phone
    assert_not Entry.exists?(name: "Secret")
  end

  test "names of past operations are suggested, except those filled in" do
    [ "Coffee to go", "Coffee" ].each { |name| create_entry(name: name) }
    @user.family.categories.create!(name: "Coffee", color: "#ffffff", lucide_icon: "coffee")

    get phone_entry_names_url(q: "coff")

    assert_select "turbo-frame#phone_entry_names button", count: 1, text: "Coffee to go"
  end

  test "names on accounts the user cannot see are not suggested" do
    create_entry(name: "Coffee to go")
    sign_in users(:family_member)
    @account.account_shares.where(user: users(:family_member)).destroy_all

    get phone_entry_names_url(q: "coff")
    assert_select "button", count: 0
  end

  test "a transfer has the phone's window too, a computer keeps the usual one" do
    get new_transfer_url, headers: phone
    assert_select "#phone_transfer_form input[name='transfer[amount]']:not([value])"

    get new_transfer_url
    assert_select "#phone_transfer_form", count: 0
    assert_select "#transfer_amount"
  end

  test "money leaves the default account unless another one is asked for" do
    @user.update!(default_account: @account)
    get new_transfer_url, headers: phone
    assert_select "input[name='transfer[from_account_id]'][value='#{@account.id}']"

    get new_transfer_url(from_account_id: accounts(:credit_card).id), headers: phone
    assert_select "input[name='transfer[from_account_id]'][value='#{accounts(:credit_card).id}']"
  end

  test "money put into an investment account is neither spending nor income" do
    get new_transfer_url(from_account_id: accounts(:investment).id), headers: phone

    assert_select "#phone_transfer_form .segmented-control", count: 0
    assert_select "#phone_transfer_form h2:not(.sr-only)", text: "New transfer"
    assert_select "#phone_transfer_form [data-action='phone-entry#close']"
  end

  test "a refused transfer comes back in the phone's window as it was filled in" do
    sent = { from_account_id: @account.id, to_account_id: @account.id, amount: "12.5", date: Date.yesterday, source_fee_amount: "2" }
    assert_no_difference "Transfer.count" do
      post transfers_url, params: { transfer: sent }, headers: phone
    end

    assert_response :unprocessable_entity
    assert_select "#phone_transfer_form .text-destructive"
    { from_account_id: @account.id, to_account_id: @account.id, amount: "12.50", date: Date.yesterday, source_fee_amount: "2" }.each do |field, value|
      assert_select "[name='transfer[#{field}]'][value='#{value}']"
    end
  end

  private
    def phone = { "User-Agent" => IPHONE }

    def entry_params(**attributes)
      chosen = { category_id: "", merchant_id: "" }.merge(attributes.slice(:category_id, :merchant_id))
      { account_id: @account.id, name: "", date: Date.current, currency: "USD", amount: "12", nature: "outflow",
        entryable_type: "Transaction", entryable_attributes: chosen }.merge(attributes.except(:category_id, :merchant_id))
    end

    def create_entry(**attributes)
      assert_difference("Entry.count", 1) { post transactions_url, params: { entry: entry_params(**attributes) }, headers: phone }
      @account.entries.order(:created_at).last
    end
end
