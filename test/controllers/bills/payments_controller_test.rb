require "test_helper"

class Bills::PaymentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    sign_in @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))
    @family = @user.family
    @family.recurring_transactions.destroy_all
    @account = accounts(:depository)
    @series = bill
    @occurrence = @series.recurring_occurrences.order(:due_on).first
    ensure_tailwind_build
  end

  test "paid stays in the window, says so and offers to take it back" do
    assert_difference -> { @account.entries.count }, 1 do
      answer :pay
    end

    assert_replaced "payment_menu", "payment_body", "payments"
    assert_select "[data-testid=payment-outcome]", text: /December is paid/ do
      assert_select "form[action=?]", undo_bill_payment_path(@occurrence)
    end
    assert_select "[data-testid=payment-row]", text: /Garage rent\s+January 27, in 27 days/

    assert_difference -> { @account.entries.count }, -1 do
      answer :undo
    end
    assert_select "[data-testid=payment-outcome]", count: 0
    assert_select "form[action=?]", pay_bill_payment_path(@occurrence)
    assert_select "[data-testid=payment-row]", text: /4 days overdue/
  end

  test "skipped moves on to the next one, and comes back" do
    answer :skip
    assert_select "[data-testid=payment-outcome]", text: /December 27 skipped/
    assert_predicate @occurrence.reload, :skipped?

    answer :undo
    assert_predicate @occurrence.reload, :scheduled?
  end

  test "an operation that looks like the payment is answered with yes or no" do
    entry = @account.entries.create!(date: Date.new(2026, 12, 28), amount: 236, currency: "USD", name: "GARAGE LTD", entryable: Transaction.new)
    suggestion = suggest entry

    get bill_url(@series), headers: { "Turbo-Frame" => "drawer" }
    assert_select "[data-testid=payment-question]", text: /Is this the payment for December\?.*GARAGE LTD.*\$236\.00/m do
      assert_select "form[action=?]", confirm_bill_payment_path(@occurrence, allocation_id: suggestion.id)
      assert_select "form[action=?]", reject_bill_payment_path(@occurrence, allocation_id: suggestion.id)
    end
    assert_select "form[action=?]", pay_bill_payment_path(@occurrence), count: 0

    answer :confirm, allocation_id: suggestion.id
    assert_predicate @occurrence.reload, :paid?
    assert_select "[data-testid=payment-history] a[href=?]", entry_path(entry)

    answer :undo
    assert_select "[data-testid=payment-question]"

    answer :reject, allocation_id: suggestion.id
    assert_predicate @occurrence.reload, :scheduled?
    assert_select "[data-testid=payment-question]", count: 0

    # Said again, from another tab.
    answer :confirm, allocation_id: suggestion.id
    assert_response :success
    assert_predicate @occurrence.reload, :scheduled?
  end

  test "the list behind keeps its order" do
    bill name: "Rent", amount: 900, due: Date.new(2027, 1, 10)

    answer :pay, from: bills_url(sort: "amount")

    assert_equal [ "Rent", "Garage rent" ], css_select("[data-testid=payment-row] .font-medium.truncate").map { |name| name.text.strip }
  end

  test "over another page the answer loads that page anew" do
    answer :pay, from: bills_url(view: "paycheck")

    assert_response :success
    assert_select "turbo-stream[action=replace]", count: 0
    assert_select "turbo-stream[action=redirect]"
    assert_predicate @occurrence.reload, :paid?

    post undo_bill_payment_url(@occurrence)
    assert_redirected_to bills_url
  end

  test "a payment shared for reading shows no buttons and takes no answer" do
    AccountShare.where(account: @account, user: users(:family_member)).destroy_all
    @account.share_with!(users(:family_member), permission: "read_only")
    @user = users(:family_member)
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))
    sign_in @user

    get bill_url(@series), headers: { "Turbo-Frame" => "drawer" }
    assert_response :success
    assert_select "form[action*='bills/payments']", count: 0

    %i[pay skip undo confirm reject].each do |name|
      answer name
      assert_response :not_found, name
    end
    assert_predicate @occurrence.reload, :scheduled?
  end

  test "an operation of an account that is not shared is neither shown nor linked" do
    member = users(:family_member)
    hidden = accounts(:investment)
    AccountShare.where(account: [ @account, hidden ], user: member).destroy_all
    @account.share_with!(member, permission: "full_control")
    suggestion = suggest hidden.entries.create!(date: Date.new(2026, 12, 28), amount: 236, currency: "USD", name: "SECRET LTD", entryable: Transaction.new)
    member.update!(preferences: member.preferences.to_h.merge("preview_features_enabled" => true))
    sign_in member

    get bills_url
    assert_select "[data-testid=payment-row]", text: /Garage rent/
    assert_no_match "SECRET LTD", response.body
    get bill_url(@series, occurrence: @occurrence.id), headers: { "Turbo-Frame" => "drawer" }
    assert_no_match "SECRET LTD", response.body

    answer :confirm, allocation_id: suggestion.id
    assert_predicate suggestion.reload, :allocation_suggested?
  end

  test "a payment of another family is not found" do
    foreign = bill(family: families(:empty), account: nil).recurring_occurrences.first

    answer :pay, occurrence: foreign

    assert_response :not_found
    assert_predicate foreign.reload, :scheduled?
  end

  private
    def answer(name, occurrence: @occurrence, from: bills_url, **params)
      post public_send("#{name}_bill_payment_url", occurrence, **params), headers: { "HTTP_REFERER" => from }, as: :turbo_stream
    end

    def assert_replaced(*targets)
      assert_response :success
      assert_equal targets, css_select("turbo-stream[action=replace]").map { |stream| stream["target"] }
    end

    def suggest(entry)
      RecurringTransaction::Allocator.new(@occurrence).allocate_matched!(entry: entry, state: "suggested", confidence: 0.7, signals: { name: 0.35 })
      @occurrence.allocations.suggested.sole
    end

    def bill(name: "Garage rent", family: @family, account: @account, amount: 250, due: Date.new(2026, 12, 27))
      family.recurring_transactions.create!(
        name: name, account: account, amount: amount, currency: "USD", expected_day_of_month: due.day, dedup_scope: name,
        anchor_date: due, last_occurrence_date: due, next_expected_date: due, status: "active", manual: true
      )
    end
end
