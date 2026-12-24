require "application_system_test_case"

class CashFlowTest < ApplicationSystemTestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @month = Date.current.beginning_of_month
    parent = @user.family.categories.create!(name: "Sankey Shopping", color: "#123456")
    child = @user.family.categories.create!(name: "Sankey Groceries", parent: parent)
    account = @user.family.accounts.create!(name: "Sankey checking", currency: "USD", balance: 0, accountable: Depository.new)
    create_transaction(account: account, category: parent, amount: 100, date: @month)
    create_transaction(account: account, category: child, amount: 50, date: @month)
  end

  test "the chart comes back with its controls after a morph refresh" do
    sign_in @user
    visit reports_path
    assert_selector "#cashflow-sankey-chart svg .sankey-link"
    # By datum rather than label: the label rule can hide a bar's label at
    # this width, and the chart has no accessible node names.
    page.execute_script(<<~JS)
      Array.from(document.querySelectorAll("#cashflow-sankey-chart svg g > path"))
        .find((bar) => bar.__data__?.name === "Sankey Shopping")
        .dispatchEvent(new MouseEvent("click", { bubbles: true }));
    JS
    assert_selector "#cashflow-sankey-chart [data-sankey-chart-target='zoomOutButton']:not([hidden])"
    # The zoomed view keeps the category and its subcategory: one flow.
    assert_selector "#cashflow-sankey-chart svg .sankey-link", count: 1

    # The sync toast refreshes the page this way once a background sync
    # finishes. The morph keeps the chart element and its controller but puts
    # the server markup back around them: no drawing, the controls in their
    # default state, and the tooltip gone from the body.
    page.execute_script(<<~JS)
      window.sankeyMorphs = 0;
      document.addEventListener("turbo:morph", () => { window.sankeyMorphs += 1; });
      document.querySelectorAll("#cashflow-sankey-chart svg").forEach((svg) => svg.setAttribute("data-stale", ""));
      Turbo.visit(window.location.href, { action: "replace" });
    JS
    assert_selector "body" do
      page.evaluate_script("window.sankeyMorphs") == 1
    end
    assert_no_selector "#cashflow-sankey-chart svg[data-stale]"
    assert_selector "#cashflow-sankey-chart svg:not([data-stale]) .sankey-link"
    assert_selector "#cashflow-sankey-chart [data-sankey-chart-target='zoomOutButton']:not([hidden])"

    find("#cashflow-sankey-chart svg text", text: "Sankey Groceries", match: :first).hover
    assert_selector ".chart-tooltip:not(.ph-no-capture)", text: "Sankey Groceries"
  end
end
