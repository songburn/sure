require "test_helper"

class CashFlowLabelsTest < ActionDispatch::IntegrationTest
  test "the chart on the home page is labelled in the user's language" do
    user = users(:family_admin)
    user.update!(locale: "ru")
    sign_in user
    accounts(:depository).entries.create!(name: "Salary", date: Date.current, amount: -100_000, currency: "USD",
                                          entryable: Transaction.new(category: categories(:income)))

    get root_path

    chart = css_select("[data-sankey-chart-data-value]").first
    names = JSON.parse(chart["data-sankey-chart-data-value"])["nodes"].pluck("name")
    assert_includes names, "Денежный поток"
    assert_includes names, "Профицит"
  end
end
