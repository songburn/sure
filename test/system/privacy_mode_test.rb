require "application_system_test_case"

class PrivacyModeTest < ApplicationSystemTestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @category = @user.family.categories.create!(name: "Private Coffee")
    @entry = create_transaction(account: accounts(:depository), name: "Flat white", date: Date.current, amount: 16, category: @category)
    sign_in @user
  end

  test "the eye is open while amounts are shown and crossed while they are hidden" do
    visit transactions_path
    assert_eye open: true, crossed: false

    turn_on_privacy_mode
    assert_eye open: false, crossed: true

    visit transactions_path
    assert_eye open: false, crossed: true

    find("[data-privacy-mode-target='toggle']", match: :first).click
    assert_no_selector "html.privacy-mode"
    assert_eye open: true, crossed: false
  end

  test "balances turn into dots of one width and the chart keeps its line" do
    visit reports_path(period_type: :last_6_months)
    turn_on_privacy_mode

    assert_selector "[data-section-key='net_worth'] [data-controller~='net-worth-chart'] svg path", visible: :all
    totals = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("[data-section-key='net_worth'] .privacy-sensitive:not(.privacy-open)"))
        .filter((element) => element.offsetParent)
        .map((element) => {
          const range = document.createRange();
          range.selectNodeContents(element);
          return [ element.textContent.trim().length, range.getBoundingClientRect().width, getComputedStyle(element, "::after").content ];
        })
    JS

    assert_operator totals.size, :>, 1
    totals.each do |length, width, dots|
      assert_operator length, :>, 1
      assert_equal 0, width.round, "a hidden amount still takes room"
      assert_equal '"••••"', dots
    end
  end

  test "operations and what was spent stay readable while income is hidden" do
    create_transaction(account: accounts(:depository), name: "Salary", date: Date.current, amount: -5000)
    turn_on_privacy_mode
    visit transactions_path(q: { types: %w[income expense] })

    assert_equal "none", dots_of("##{dom_id(@entry)} p.privacy-sensitive")
    assert_equal "none", dots_of("#total-expense")
    assert_match(/•+/, dots_of("#total-income"))
  end

  test "money coming in is hidden, and so is the total of its day" do
    salary = create_transaction(account: accounts(:depository), name: "Salary", date: Date.current - 1, amount: -5000)
    turn_on_privacy_mode
    visit transactions_path

    assert_equal '"••••"', dots_of("##{dom_id(salary)} p.privacy-sensitive")
    assert_equal '"••••"', dots_of("#entry-group-#{salary.date}-totals")
    assert_equal "none", dots_of("##{dom_id(@entry)} p.privacy-sensitive")

    visit transaction_path(salary)
    assert_equal '"••••••"', dots_of("##{dom_id(salary, :header)} span.privacy-sensitive")
    assert_equal "disc", page.evaluate_script("getComputedStyle(arguments[0]).webkitTextSecurity", find_field("entry[amount]"))
  end

  test "what went into a vehicle is hidden in the list, above it and in its window" do
    move = ->(to) { Transfer::Creator.new(family: @user.family, source_account_id: accounts(:depository).id, destination_account_id: accounts(to).id, date: Date.current, amount: 300).create }
    car, card = move.(:vehicle), move.(:credit_card)
    row = ->(transfer) { "##{dom_id(transfer.outflow_transaction.entry)} p.privacy-sensitive" }
    turn_on_privacy_mode
    visit transactions_path

    assert_equal '"••••"', dots_of(row.(car))
    assert_equal "none", dots_of(row.(card))
    assert_equal "none", dots_of("#entry-group-#{Date.current}-totals")

    visit transactions_path(q: { types: %w[transfer] })
    assert_equal '"••••"', dots_of("#total-outflow")

    visit transfer_path(car)
    assert_equal '"••••••"', dots_of("dialog span.text-2xl.privacy-sensitive")
  end

  test "the amounts by category are hidden, in the list and inside a category" do
    create_transaction(account: accounts(:depository), date: Date.current, amount: -5000, category: categories(:income))
    turn_on_privacy_mode
    visit reports_path(period_type: :monthly)
    click_button I18n.t("reports.compact.views.list")

    row = "[data-category='category-%s'] td span.privacy-sensitive"
    assert_equal '"••••"', dots_of(row % @category.id)
    assert_equal '"••••"', dots_of(row % categories(:income).id)

    page.driver.browser.manage.window.resize_to(500, 900)
    visit reports_path(period_type: :last_6_months)
    click_button I18n.t("reports.compact.views.list")
    phone_row = find("[data-testid='breakdown-phone'] summary", text: "Private Coffee")
    assert_equal '"••••"', dots_of("span.privacy-sensitive.shrink-0", within: phone_row)

    phone_row.click
    within("[data-testid='category-months']") do
      find("button[aria-label*='$16']").click
      assert_text I18n.l(Date.current, format: :month_year)
      assert_no_selector ".privacy-amount", visible: true
      assert_no_selector ".privacy-open"
      assert_equal '"••••"', dots_of("[data-category-months-target='caption'] .privacy-sensitive")
    end
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1400)
  end

  test "how far a category is from normal is told without the amount" do
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    1.upto(5) { |months| create_transaction(account: accounts(:depository), date: Date.current.beginning_of_month << months, amount: 500, category: @category) }
    create_transaction(account: accounts(:depository), date: Date.current, amount: 4000, category: @category)
    turn_on_privacy_mode
    visit reports_path(period_type: :monthly)
    click_button I18n.t("reports.compact.views.list")

    change = find("[data-category='category-#{@category.id}'] .text-destructive")
    assert_match(/\A\+\$[\d,]+ to normal\z/, change.text(:all).squish)
    assert_equal '"••••"', dots_of(".privacy-sensitive", within: change)
    assert_equal "none", page.evaluate_script("getComputedStyle(arguments[0], '::after').content", change)
  end

  # An amount coloured by an element inside the hidden one would leave the dots without its colour.
  test "the dots have the colour of the amount they stand for, on every page" do
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    family = @user.family
    create_transaction(account: accounts(:depository), name: "Salary", date: Date.current - 40, amount: -5000, category: categories(:income))
    budget = Budget.find_or_bootstrap(family, start_date: Date.current, user: @user)
    budget.update!(budgeted_spending: 10, expected_income: 10)
    turn_on_privacy_mode

    pages = [
      root_path, transactions_path, transaction_path(@entry), portfolio_path, goals_path, goal_path(goals(:vacation_italy)),
      reports_path(period_type: :monthly), reports_path(period_type: :last_6_months), budget_path(budget),
      bills_path, bills_path(sort: "amount"), bills_path(view: "paycheck"), holding_path(holdings(:one)),
      *%i[depository investment loan credit_card].map { |name| account_path(accounts(name)) }
    ]
    colours = Set.new
    wrong = pages.flat_map do |path|
      visit path
      assert_selector "html.privacy-mode"
      dots_on_page.filter_map do |dots, amount, html|
        colours << dots
        "#{path}: #{html}" if dots != amount
      end
    end
    assert_empty wrong.uniq
    assert_operator colours.size, :>, 2, "neither gains nor losses were on these pages"
  end

  # Looks for the amounts themselves, so a page that forgets to hide one fails.
  test "no page shows what came in" do
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    account = accounts(:depository)
    family = @user.family
    merchant = family.merchants.create!(name: "Employer", type: "FamilyMerchant")
    salary = create_transaction(account: account, name: "Salary", date: Date.current, amount: -7654.32,
                                category: categories(:food_and_drink), merchant: merchant)
    # Booked in a category of spending the first one is a refund, which reports take off the spending.
    create_transaction(account: account, name: "Salary", date: Date.current, amount: -7654.32, category: categories(:income))
    trip = family.trips.create!(name: "Italy", starts_on: Date.current - 1, ends_on: Date.current + 1, currency: "USD")
    trip.add(salary.entryable)
    # Net totals of a trip or a category are spending and stay readable.
    trip.add(create_transaction(account: account, name: "Dinner", date: Date.current, amount: 100, category: categories(:food_and_drink)).entryable)
    income = family.recurring_transactions.create!(
      name: "Payroll", account: account, amount: -8765.43, currency: "USD", bill_type: "income",
      expected_day_of_month: Date.current.day, anchor_date: Date.current, last_occurrence_date: Date.current,
      next_expected_date: Date.current, status: "active", manual: true
    )
    RecurringTransaction::OccurrenceGenerator.new(income).generate!
    budget = Budget.find_or_bootstrap(family, start_date: Date.current, user: @user)
    budget_category = budget.budget_categories.find_by!(category: categories(:food_and_drink))
    turn_on_privacy_mode

    pages = [
      transactions_path, transaction_path(salary), new_transaction_split_path(salary), transactions_categorize_path,
      account_path(account), merchant_path(merchant), trips_path, trip_path(trip), reports_path, budget_path(budget),
      budget_budget_category_path(budget, budget_category), recurring_transactions_path,
      bills_path, bills_path(sort: "amount"), bills_path(view: "paycheck"),
      bill_path(income), edit_recurring_transaction_path(income), recurring_occurrence_path(income.recurring_occurrences.first)
    ]
    found = []
    readable = pages.filter_map do |path|
      visit path
      assert_selector "html.privacy-mode"
      result = incoming_amounts_on_page
      found << path if result["hidden"].positive?
      [ path, result["readable"] ] if result["readable"].any?
    end
    assert_empty readable, "these pages show money coming in"
    # These list no income of their own; every other page does.
    without_income = [ transactions_categorize_path, trips_path, budget_path(budget), recurring_transactions_path,
                       bills_path, bills_path(sort: "amount") ]
    assert_empty pages - found - without_income, "the amounts were not on these pages at all"
  end

  private

    # The colour of the dots and that of the first amount they hide.
    def dots_on_page
      wait_until { page.evaluate_script("!document.querySelector('turbo-frame[busy]')") }
      page.evaluate_script(<<~JS)
        [ ...document.querySelectorAll(".privacy-sensitive") ].flatMap((element) => {
          if (!getComputedStyle(element).fontFamily.includes("Privacy Blank")) return [];
          const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
          while (walker.nextNode() && !/\\d/.test(walker.currentNode.data)) {}
          const amount = walker.currentNode;
          if (amount === element || !/\\d/.test(amount.data ?? "")) return [];
          const dots = getComputedStyle(element, "::after").webkitTextFillColor;
          return [ [ dots, getComputedStyle(amount.parentElement).color, element.outerHTML.slice(0, 250) ] ];
        })
      JS
    end

    def incoming_amounts_on_page
      page.evaluate_async_script(<<~JS)
        const done = arguments[0];
        const pattern = /(7[,\\s]?654|8[,\\s]?765)[.,]\\d\\d/;
        const check = () => {
          const result = { readable: [], hidden: 0 };
          const add = (element, hidden) => hidden ? result.hidden++ : result.readable.push(element.outerHTML.slice(0, 300));
          const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
          while (walker.nextNode()) {
            const element = walker.currentNode.parentElement;
            if (!pattern.test(walker.currentNode.data) || element.closest("script, style, template")) continue;
            const style = getComputedStyle(element);
            add(element, style.fontFamily.includes("Privacy Blank") || element.closest(".privacy-sensitive:not(.privacy-open) > *") && !element.checkVisibility());
          }
          document.querySelectorAll("input:not([type=hidden])").forEach((input) => {
            if (pattern.test(input.value)) add(input, getComputedStyle(input).webkitTextSecurity === "disc");
          });
          return result;
        };
        const settled = () => !document.querySelector("turbo-frame[busy]");
        const started = Date.now();
        const wait = () => settled() || Date.now() - started > 4000 ? done(check()) : setTimeout(wait, 50);
        setTimeout(wait, 150);
      JS
    end

    def turn_on_privacy_mode
      find("[data-privacy-mode-target='toggle']", match: :first).click
      assert_selector "html.privacy-mode"
    end

    # Which of the two icons is seen once the animation is over: a click lands only on what isn't clipped.
    def assert_eye(open:, crossed:)
      seen = page.evaluate_async_script(<<~JS)
        const done = arguments[0];
        const button = Array.from(document.querySelectorAll("[data-privacy-mode-target='toggle']")).find((element) => element.offsetParent);
        Promise.all(button.getAnimations({ subtree: true }).map((animation) => animation.finished)).then(() => {
          done([ "open", "crossed" ].map((name) => {
            const icon = button.querySelector(`.privacy-eye-${name}`);
            const box = icon.getBoundingClientRect();
            icon.style.pointerEvents = "bounding-box";
            const found = document.elementsFromPoint(box.x + box.width / 2, box.y + box.height / 2).includes(icon);
            icon.style.pointerEvents = "";
            return found;
          }));
        });
      JS
      assert_equal [ open, crossed ], seen
    end

    def dots_of(selector, within: page)
      element = within.find(selector, match: :first)
      page.evaluate_script("getComputedStyle(arguments[0], '::after').content", element)
    end
end
