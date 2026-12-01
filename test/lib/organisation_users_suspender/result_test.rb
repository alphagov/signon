require "test_helper"

class OrganisationUsersSuspender::ResultTest < ActiveSupport::TestCase
  test "a failure whose change persisted says to push manually, whichever operation it was" do
    suspended = OrganisationUsersSuspender::Result.new(processed: 1, failed: [{ id: 120, error: "Redis::CannotConnectError", message: "connection refused", suspended: true }])
    unsuspended = OrganisationUsersSuspender::Result.new(processed: 1, failed: [{ id: 121, error: "Redis::CannotConnectError", message: "connection refused", suspended: false }])

    assert_match(/change persisted but was not propagated; push manually: PermissionUpdater\.perform_on\(User\.find\(120\)\)/,
                 suspended.failure_details(suspending: true).first)
    assert_match(/change persisted but was not propagated; push manually: PermissionUpdater\.perform_on\(User\.find\(121\)\)/,
                 unsuspended.failure_details(suspending: false).first)
  end

  test "a failure whose change did not persist says a re-run will retry it" do
    persisted_in_suspend = OrganisationUsersSuspender::Result.new(processed: 0, failed: [{ id: 120, error: "ActiveRecord::RecordInvalid", message: "Validation failed: Name can't be blank", suspended: false }])
    persisted_in_unsuspend = OrganisationUsersSuspender::Result.new(processed: 0, failed: [{ id: 120, error: "ActiveRecord::StatementInvalid", message: "Lock wait timeout", suspended: true }])

    assert_match(/change did not persist; re-running this task will retry this user/, persisted_in_suspend.failure_details(suspending: true).first)
    assert_match(/change did not persist; re-running this task will retry this user/, persisted_in_unsuspend.failure_details(suspending: false).first)
  end

  test "an unknown state is reported as such" do
    result = OrganisationUsersSuspender::Result.new(processed: 0, failed: [{ id: 120, error: "ActiveRecord::ConnectionNotEstablished", message: "connection lost", suspended: "unknown" }])

    assert_equal("FAILED User ID 120 (ActiveRecord::ConnectionNotEstablished: connection lost), state unknown (database unreachable?); check /users/120/edit", result.failure_details(suspending: false).first)
  end
end
