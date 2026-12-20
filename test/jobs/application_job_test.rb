require "test_helper"

class ApplicationJobTest < ActiveJob::TestCase
  test "jobs wait for the transaction to commit" do
    ApplicationRecord.transaction do
      PaymentEventJob.perform_later(42)
      assert_no_enqueued_jobs
    end

    assert_enqueued_with(job: PaymentEventJob, args: [ 42 ])
  end

  test "rolled back transactions discard their jobs" do
    assert_no_enqueued_jobs do
      ApplicationRecord.transaction do
        PaymentEventJob.perform_later(42)
        raise ActiveRecord::Rollback
      end
    end
  end
end
