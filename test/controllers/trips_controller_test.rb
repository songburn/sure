require "test_helper"

class TripsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @user.update_columns(locale: "en")
    @family = @user.family
    @account = accounts(:depository)
    @trip = @family.trips.create!(name: "Italy", starts_on: 2.days.ago.to_date, ends_on: 2.days.from_now.to_date, currency: "EUR")
  end

  test "lists trips and opens from Reports" do
    get trips_url
    assert_response :success
    assert_select "a[href=?]", trip_path(@trip)

    get reports_url
    assert_select "a[href=?]", trips_path
  end

  test "the latest trip is on top of the list" do
    old = @family.trips.create!(name: "April", starts_on: 90.days.ago.to_date, ends_on: 85.days.ago.to_date)
    later = @family.trips.create!(name: "Spain", starts_on: 30.days.from_now.to_date, ends_on: 35.days.from_now.to_date)

    get trips_url

    links = css_select("a[href^='/trips/']").map { |link| link["href"] } - [ new_trip_path ]
    assert_equal [ later, @trip, old ].map { |trip| trip_path(trip) }, links
  end

  test "an empty list offers to add a trip" do
    @trip.destroy_with_tag!

    get trips_url
    assert_select "a[href=?]", new_trip_path
  end

  test "shows what a trip cost" do
    entry = create_transaction(account: @account, amount: 12, date: Date.current, name: "Gelato", category: categories(:food_and_drink))
    @trip.add(entry.transaction)

    get trip_url(@trip)

    assert_response :success
    assert_select "a[href=?]", entry_path(entry), text: /Gelato/
  end

  test "lists an operation left out of the statistics and counts it in its day" do
    entry = create_transaction(account: @account, amount: 700, date: Date.current, name: "Flights", excluded: true)
    @trip.add(entry.transaction)

    get trip_url(@trip)

    assert_select "a[href=?]", entry_path(entry), text: /Flights/
    assert_select "p", text: "-$700.00"
  end

  test "a trip that starts today or later opens at once" do
    post trips_url, params: { trip: { name: "Spain", starts_on: Date.tomorrow, ends_on: 5.days.from_now.to_date, traveler_id: "", currency: "" } }

    trip = @family.trips.newest_first.first
    assert_redirected_to trip_url(trip)
    assert_nil trip.currency
    assert_nil trip.traveler
  end

  test "a trip that has begun asks to collect its spending" do
    post trips_url, params: { trip: { name: "Spain", starts_on: 20.days.ago.to_date, ends_on: 15.days.ago.to_date } }

    assert_redirected_to trip_collection_url(@family.trips.find_by!(tag: @family.tags.find_by!(name: "Spain")))
  end

  test "wrong dates show the form again" do
    post trips_url, params: { trip: { name: "Spain", starts_on: Date.current, ends_on: Date.yesterday } }

    assert_response :unprocessable_entity
  end

  test "edits and deletes" do
    get edit_trip_url(@trip)
    assert_response :success

    patch trip_url(@trip), params: { trip: { name: "Sicily" } }
    assert_redirected_to trip_url(@trip)
    assert_equal "Sicily", @trip.reload.name

    delete trip_url(@trip)
    assert_redirected_to trips_url
    assert_not Trip.exists?(@trip.id)
  end

  test "collects by dates" do
    entry = create_transaction(account: @account, amount: 12, date: Date.current, name: "Gelato")

    get trip_collection_url(@trip)
    assert_select "input[type=checkbox][value=?]", entry.id

    patch trip_collection_url(@trip), params: { entry_ids: [ entry.id ] }
    assert_redirected_to trip_url(@trip)
    assert_includes @trip.tag.transactions, entry.transaction
  end

  test "another family's trip is out of reach" do
    trip = families(:empty).trips.create!(name: "Foreign", starts_on: Date.current, ends_on: Date.current)

    get trip_url(trip)
    assert_response :not_found

    patch trip_collection_url(trip), params: { entry_ids: [] }
    assert_response :not_found
  end

  test "a transaction entered during the trip starts in its currency and joins it" do
    get new_transaction_url
    assert_select "select[name='entry[currency]'] option[selected][value=EUR]"

    post transactions_url, params: { entry: { account_id: @account.id, name: "Gelato", date: Date.current, amount: 5, currency: "EUR", nature: "outflow", entryable_type: "Transaction", entryable_attributes: { category_id: "" } } }

    transaction = @account.entries.find_by!(name: "Gelato").transaction
    assert_equal [ @trip.tag ], transaction.tags.to_a
    assert_not transaction.locked?(:tag_ids)
  end
end
