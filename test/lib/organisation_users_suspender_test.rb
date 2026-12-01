require "test_helper"

class OrganisationUsersSuspenderTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @organisation = create(:organisation, slug: "government-digital-service")
    @reason_for_suspension = "reason for suspension"
  end

  test "suspends users who belong to the organisation" do
    organisation_user = create(:user, organisation: @organisation)

    suspender.suspend

    organisation_user.reload

    assert organisation_user.suspended?
    assert_equal organisation_user.reason_for_suspension, @reason_for_suspension
  end

  test "unsuspends users who belong to the organisation" do
    suspended_user = create(:user, organisation: @organisation, suspended_at: Time.zone.today, reason_for_suspension: @reason_for_suspension)

    suspender.unsuspend

    suspended_user.reload

    assert_not suspended_user.suspended?
    assert_nil suspended_user.reason_for_suspension
  end

  test "doesn't modify users who belong to other organisations" do
    other_reason_for_suspension = "traitor"

    suspended_user = create(:user, organisation: create(:organisation, slug: "other-organisation"), suspended_at: Time.zone.today, reason_for_suspension: other_reason_for_suspension)

    suspender.suspend

    suspended_user.reload

    assert suspended_user.suspended?
    assert_equal suspended_user.reason_for_suspension, other_reason_for_suspension

    suspender.unsuspend

    assert suspended_user.reload.suspended?
  end

  test "unsuspends only users who were suspended for the given reason" do
    matching_user = create(:suspended_user, organisation: @organisation, reason_for_suspension: @reason_for_suspension)
    other_user = create(:suspended_user, organisation: @organisation, reason_for_suspension: "foreign intelligence asset")

    result = suspender.unsuspend

    assert_not matching_user.reload.suspended?
    assert_equal 1, result.processed
    assert other_user.reload.suspended?
    assert_equal "foreign intelligence asset", other_user.reason_for_suspension
  end

  test "returns the count of users who got suspended" do
    create_list(:user, 2, organisation: @organisation)

    result = suspender.suspend

    assert_equal 2, result.processed
    assert_empty result.failed
    assert User.with_organisation(@organisation).all?(&:suspended?)
  end

  test "reports a user whose suspension could not be persisted" do
    user = create(:user, organisation: @organisation)
    user.update_column(:name, "")

    result = suspender.suspend

    assert_equal 0, result.processed
    assert_equal "ActiveRecord::RecordInvalid", result.failed.first[:error]
    assert_match(/Name can.t be blank/, result.failed.first[:message])
    assert_equal false, result.failed.first[:suspended]
    assert_not user.reload.suspended?
    assert_no_enqueued_emails
  end

  test "records suspension in event log with the organisation and reason" do
    users = create_list(:user, 2, organisation: @organisation)
    users.each do |user|
      EventLog.expects(:record_event)
        .with(responds_with(:email, user.email), EventLog::ACCOUNT_BULK_SUSPENDED,
              trailing_message: "organisation: government-digital-service; reason: reason for suspension")
    end

    suspender.suspend
  end

  test "records unsuspension in event log with the organisation and reason" do
    user = create(:suspended_user, organisation: @organisation, reason_for_suspension: @reason_for_suspension)

    EventLog.expects(:record_event)
      .with(responds_with(:email, user.email), EventLog::ACCOUNT_BULK_UNSUSPENDED,
            trailing_message: "organisation: government-digital-service; reason: reason for suspension")

    suspender.unsuspend
  end

  test "enqueues suspension notifications" do
    create_list(:user, 2, organisation: @organisation)

    assert_enqueued_emails(2) { suspender.suspend }
  end

  test "syncs permissions with downstream apps to inform them about suspension" do
    user = create(:user, organisation: @organisation)
    PermissionUpdater.expects(:perform_on).with(user)

    suspender.suspend
  end

  test "enforces downstream apps to log-off the suspended user" do
    user = create(:user, organisation: @organisation)
    ReauthEnforcer.expects(:perform_on).with(user)

    suspender.suspend
  end

  test "revokes all authorisations (`Doorkeeper::AccessToken`s)" do
    user = create(:user, organisation: @organisation)
    create(:access_token, resource_owner_id: user.id)
    create(:access_token, resource_owner_id: user.id)

    suspender.suspend

    assert user.authorisations.all?(&:revoked?)
  end

  test "keeps going when suspending one user fails and reports that user" do
    _a, b, _c = create_list(:user, 3, organisation: @organisation)

    PermissionUpdater.stubs(:perform_on)
    PermissionUpdater.expects(:perform_on).with(b).raises(Redis::CannotConnectError, "connection refused")

    result = suspender.suspend

    assert_equal 2, result.processed
    assert_equal(
      [{ id: b.id, error: "Redis::CannotConnectError", message: "connection refused", suspended: true }],
      result.failed,
    )

    assert User.with_organisation(@organisation).all?(&:suspended?)
    assert_enqueued_emails(2)
  end

  test "keeps going when unsuspending one user fails and reports that user" do
    _a, b, _c = create_list(:suspended_user, 3, organisation: @organisation, reason_for_suspension: @reason_for_suspension)

    PermissionUpdater.stubs(:perform_on)
    PermissionUpdater.expects(:perform_on).with(b).raises(Redis::CannotConnectError, "connection refused")

    result = suspender.unsuspend

    assert_equal 2, result.processed
    assert_equal(
      [{ id: b.id, error: "Redis::CannotConnectError", message: "connection refused", suspended: false }],
      result.failed,
    )
    assert User.with_organisation(@organisation).none?(&:suspended?)
  end

  test "keeps reporting when the database is unreachable while recording a failure" do
    user = create(:user, organisation: @organisation)
    User.any_instance.stubs(:reload).raises(ActiveRecord::ConnectionNotEstablished, "connection lost")

    result = suspender.suspend

    assert_equal 0, result.processed
    assert_equal({ id: user.id, error: "ActiveRecord::ConnectionNotEstablished", message: "connection lost", suspended: "unknown" }, result.failed.first)
  end

  test "a second run is a no-op once everyone is suspended" do
    create_list(:user, 2, organisation: @organisation)
    suspender.suspend

    result = nil
    assert_no_enqueued_emails { result = suspender.suspend }

    assert_equal 0, result.processed
    assert_empty result.failed
  end

private

  def suspender
    OrganisationUsersSuspender.new(organisation: @organisation, reason_for_suspension: @reason_for_suspension)
  end
end
