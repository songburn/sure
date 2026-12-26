require "application_system_test_case"

class CategoryRulePromptTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  # The shop has a rule and a payment the rule filled, so another category raises the question.
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(rule_prompts_disabled: false)
    @family = @user.family
    @family.rules.destroy_all
    @groceries = @family.categories.create!(name: "Shop groceries", color: "#4da568")
    @categories = [ "Shop cafe", "Shop gifts" ].map { |name| @family.categories.create!(name: name, color: "#e99537") }
    @rule = @family.rules.create!(name: "Zabka", resource_type: "transaction", active: true,
      conditions: [ Rule::Condition.new(condition_type: "transaction_name", operator: "starts_with", value: "Zabka") ],
      actions: [ Rule::Action.new(action_type: "set_transaction_category", value: @groceries.id) ])
    @past = pay("Zabka Z1")
    @entry = pay("Zabka Z2")
    page.current_window.resize_to(1280, 900)
  end

  test "a shop with nothing else to change is remembered without a word" do
    @past.destroy!
    visit transactions_url
    assign_category @categories.first

    assert_no_selector "#cta *", visible: :all
    assert_equal @categories.first.id, @rule.actions.sole.reload.value
  end

  test "closing the question changes nothing and it comes back next time" do
    visit transactions_url
    assign_category @categories.first

    within("#cta") do
      assert_text "Zabka: always “#{@categories.first.name}”?"
      assert_text "1 more operation of this shop has another category."
      click_button "Close"
    end
    assert_no_selector "#cta *", visible: :all
    assert_equal @groceries.id, @rule.actions.sole.reload.value

    assign_category @categories.second
    assert_selector "#cta", text: "Zabka: always “#{@categories.second.name}”?"
  end

  test "the page behind the question is dimmed, and a click there closes it" do
    visit transactions_url
    assign_category @categories.first
    assert_selector "#cta button", text: "All new ones"

    corners = "[[5, 5], [innerWidth - 5, 5], [5, innerHeight - 5], [innerWidth - 5, innerHeight - 5]]"
    assert page.evaluate_script("#{corners}.every(([x, y]) => document.elementFromPoint(x, y).matches('[data-testid=cta-backdrop]'))")

    page.driver.browser.action.move_to_location(20, 700).click.perform
    assert_no_selector "#cta *", visible: :all
    assert_equal @groceries.id, @rule.actions.sole.reload.value
  end

  test "only this one ends the questions about the shop" do
    visit transactions_url
    assign_category @categories.first
    within("#cta") { click_button "Only this one" }
    assert_no_selector "#cta *", visible: :all

    assign_category @categories.second
    assert_no_selector "#cta *", visible: :all
    assert_equal @groceries.id, @rule.actions.sole.reload.value
  end

  test "past ones too redraws their rows" do
    visit transactions_url
    assign_category @categories.first
    within("#cta") { click_button "Past ones too" }

    assert_selector "##{dom_id(@past.entryable, 'category_menu_desktop')} [data-testid='category-name']", text: @categories.first.name
    assert_equal @categories.first.id, @rule.actions.sole.reload.value
  end

  test "the buttons of the question stay inside it in Russian on a phone" do
    @user.update!(locale: "ru")
    visit transactions_url
    assign_category @categories.first
    assert_selector "#cta button", text: "Все новые"
    page.current_window.resize_to(500, 900)

    overflow = page.evaluate_script(<<~JS)
      (() => {
        const toast = document.querySelector("#cta > div").getBoundingClientRect();
        return [...document.querySelectorAll("#cta button")]
          .map((el) => el.getBoundingClientRect())
          .filter((r) => r.left < toast.left - 0.5 || r.right > toast.right + 0.5).length;
      })()
    JS
    assert_equal 0, overflow
  end

  test "a prompt from the transaction drawer waits until the drawer closes" do
    visit transactions_url
    open_drawer @entry
    assign_category_in_drawer @categories.first

    # The drawer sits in the browser's top layer: a prompt rendered now would be hidden behind it.
    assert_no_selector "#cta *", visible: :all

    close_drawer
    assert_selector "#cta", text: "Zabka: always “#{@categories.first.name}”?"
  end

  test "a held prompt survives the drawer being replaced by another one" do
    other_entry = @user.family.entries.transactions.where.not(id: @entry.id).order(date: :desc).first

    visit transactions_url
    open_drawer @entry
    assign_category_in_drawer @categories.first

    # Swapping the drawer's content removes the open dialog without a close event.
    open_drawer other_entry
    assert_no_selector "#cta *", visible: :all

    close_drawer
    assert_selector "#cta", text: "Zabka: always “#{@categories.first.name}”?"
  end

  test "a held prompt shows when the open dialog is removed without closing" do
    visit transactions_url
    open_drawer @entry
    assign_category_in_drawer @categories.first
    assert_no_selector "#cta *", visible: :all

    # Like a stream replacing the modal frame with an empty one: no close event fires.
    page.execute_script(%(document.querySelector("turbo-frame#drawer").replaceChildren()))

    assert_selector "#cta", text: "Zabka: always “#{@categories.first.name}”?"
  end

  test "a held prompt shows when the open attribute is removed from the dialog" do
    visit transactions_url
    open_drawer @entry
    assign_category_in_drawer @categories.first
    assert_no_selector "#cta *", visible: :all

    page.execute_script(%(document.querySelector("turbo-frame#drawer dialog[open]").removeAttribute("open")))

    assert_selector "#cta", text: "Zabka: always “#{@categories.first.name}”?"
  end

  private
    def pay(name)
      accounts(:depository).entries.create!(name: name, amount: 5, currency: "USD", date: Date.current,
        entryable: Transaction.new(category: @groceries))
    end

    def open_drawer(entry)
      page.execute_script <<~JS
        document.querySelector("turbo-frame#drawer").src = "#{transaction_url(entry)}"
      JS
      assert_selector "turbo-frame#drawer dialog[open] ##{dom_id(entry, :header)}"
    end

    def assign_category_in_drawer(category)
      within "turbo-frame#drawer [data-controller='category-select']" do
        find("button", match: :first).click
        find("button[data-category-id='#{category.id}']").click
      end
      assert_selector "##{dom_id(@entry)}", text: category.name
    end

    def close_drawer
      find("turbo-frame#drawer dialog[open]").send_keys(:escape)
      assert_no_selector "turbo-frame#drawer dialog[open]"
    end

    def assign_category(category)
      within "##{dom_id(@entry.entryable, 'category_menu_desktop')}" do
        find("button", match: :first).click
      end

      within "turbo-frame#category_dropdown" do
        find("input[type='search']").fill_in with: category.name
        find("##{dom_id(category, 'category_option')} button", match: :first).click
      end

      assert_selector "##{dom_id(@entry.entryable, 'category_menu_desktop')} [data-testid='category-name']", text: category.name
    end
end
