require "test_helper"

class RecurringAutomationJobTest < ActiveJob::TestCase
  setup { @family = families(:dylan_family) }

  test "without arguments it starts one job per family" do
    assert_enqueued_jobs(Family.count, only: RecurringAutomationJob) { RecurringAutomationJob.perform_now }
  end

  test "today is the family's own day" do
    @family.update!(timezone: "Pacific/Auckland")
    RecurringTransaction::AutoRecorder.any_instance.expects(:run!).with { @today = Date.current }

    travel_to(Time.utc(2026, 12, 15, 20)) { RecurringAutomationJob.perform_now(@family.id) }

    assert_equal Date.new(2026, 12, 16), @today
  end

  test "it waits for another run of the bills pipeline" do
    RecurringTransaction::Pipeline.stubs(:with_family_lock).returns(false)

    assert_enqueued_with(job: RecurringAutomationJob) { RecurringAutomationJob.perform_now(@family.id) }
  end

  test "a family that switched bills off is skipped" do
    @family.update!(recurring_transactions_disabled: true)
    RecurringTransaction::AutoRecorder.any_instance.expects(:run!).never

    RecurringAutomationJob.perform_now(@family.id)
  end
end
