require "test_helper"

class TripTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @partner = users(:family_member)
    @family = @user.family
    @account = accounts(:depository)
    @trip = @family.trips.create!(name: "Italy", starts_on: 3.days.ago.to_date, ends_on: 3.days.from_now.to_date)
  end

  test "a new trip makes its tag or takes over an existing one" do
    assert_equal "Italy", @trip.tag.name

    spain = @family.tags.create!(name: "Spain")
    assert_no_difference -> { Tag.count } do
      trip = @family.trips.create!(name: " Spain ", starts_on: Date.current, ends_on: Date.current)
      assert_equal spain, trip.tag
    end
  end

  test "renaming a trip renames its tag" do
    @trip.update!(name: "Sicily")

    assert_equal "Sicily", @trip.tag.reload.name
  end

  test "a name of another trip or tag is refused" do
    @family.tags.create!(name: "Spain")

    assert_not @family.trips.new(name: "Italy", starts_on: Date.current, ends_on: Date.current).valid?
    assert_not @trip.update(name: "Spain")
    assert @trip.errors.of_kind?(:name, :taken)
  end

  test "dates in order, a known currency and a traveler of the family are required" do
    trip = @family.trips.new(name: "", starts_on: Date.current, ends_on: 1.day.ago.to_date, currency: "zzz", traveler: users(:empty))

    assert_not trip.valid?
    assert_equal %i[currency ends_on name traveler], trip.errors.attribute_names.intersection(%i[currency ends_on name traveler]).sort
  end

  test "spending within the dates gets the tag without locking it" do
    entry = create_transaction(account: @account, amount: 10, date: Date.current)
    Trip.mark(entry, user: @user)

    assert_equal [ @trip.tag ], entry.transaction.reload.tags.to_a
    assert_not entry.transaction.locked?(:tag_ids)
  end

  test "income, transfers and other dates are left out" do
    income = create_transaction(account: @account, amount: -10, date: Date.current)
    transfer = create_transaction(account: @account, amount: 10, date: Date.current, kind: "funds_movement")
    earlier = create_transaction(account: @account, amount: 10, date: 10.days.ago.to_date)

    [ income, transfer, earlier ].each do |entry|
      Trip.mark(entry, user: @user)
      assert_empty entry.transaction.reload.tags
    end
  end

  test "a trip of one member takes only what they record" do
    @trip.update!(traveler: @partner)
    assert_nil Trip.for(@user)
    assert_equal @trip, Trip.for(@partner)
  end

  test "a member's own trip wins over the family's" do
    own = @family.trips.create!(name: "Work", starts_on: 5.days.ago.to_date, ends_on: Date.current, traveler: @user)

    assert_equal own, Trip.for(@user)
    assert_equal @trip, Trip.for(@partner)
  end

  test "deleting the trip or its tag keeps the transactions" do
    entry = create_transaction(account: @account, amount: 10, date: Date.current)
    @trip.add(entry.transaction)

    @trip.destroy_with_tag!

    assert_not Trip.exists?(@trip.id)
    assert Entry.exists?(entry.id)
  end

  test "in lists of tags trips come first, the latest on top" do
    old = @family.trips.create!(name: "April", starts_on: 90.days.ago.to_date, ends_on: 85.days.ago.to_date)
    older = @family.trips.create!(name: "Zoo", starts_on: 200.days.ago.to_date, ends_on: 199.days.ago.to_date)

    names = @family.tags.alphabetically.pluck(:name)

    assert_equal [ @trip, old, older ].map(&:name), names.first(3)
    assert_equal [ "Emergency fund", "Test", "Trips" ], names.drop(3)
  end

  test "days passed" do
    assert_equal 4, @trip.days_passed
    assert_equal 0, Trip.new(starts_on: Date.tomorrow, ends_on: 5.days.from_now.to_date).days_passed
    assert_equal 2, Trip.new(starts_on: 9.days.ago.to_date, ends_on: 8.days.ago.to_date).days_passed
  end
end
