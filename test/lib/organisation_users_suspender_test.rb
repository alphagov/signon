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

    assert_equal 1, suspender.unsuspend
    assert_not matching_user.reload.suspended?
    assert other_user.reload.suspended?
    assert_equal "foreign intelligence asset", other_user.reason_for_suspension
  end

  test "returns the count of users who got suspended" do
    create_list(:user, 2, organisation: @organisation)

    assert_equal 2, suspender.suspend
    assert User.with_organisation(@organisation).all?(&:suspended?)
  end

  test "stops with an error when a suspension could not be persisted" do
    user = create(:user, organisation: @organisation)
    user.update_column(:name, "")
    access_token = create(:access_token, resource_owner_id: user.id)

    error = assert_raises(OrganisationUsersSuspender::Failure) { suspender.suspend }

    assert_equal ActiveRecord::RecordInvalid, error.cause.class
    assert_match(/user #{user.id} - ActiveRecord::RecordInvalid: .*Name can.t be blank/, error.message)
    assert_not user.reload.suspended?
    assert_not access_token.reload.revoked?
    assert_empty bulk_suspension_events_for(user)
    assert_no_enqueued_emails
  end

  test "stops at the first failure when suspending and leaves the failing user unchanged" do
    a, b, c = create_list(:user, 3, organisation: @organisation)

    PermissionUpdater.stubs(:perform_on)
    PermissionUpdater.stubs(:perform_on).with(b).raises(Redis::CannotConnectError, "connection refused")

    error = assert_raises(OrganisationUsersSuspender::Failure) { suspender.suspend }

    assert_equal Redis::CannotConnectError, error.cause.class
    assert_match(/user #{b.id} - Redis::CannotConnectError: connection refused/, error.message)
    assert a.reload.suspended?
    assert_not b.reload.suspended?
    assert_not c.reload.suspended?
    assert_equal 1, bulk_suspension_events_for(a).size
    assert_empty bulk_suspension_events_for(b)
    assert_enqueued_emails(1)
  end

  test "a re-run after a failure finishes the remaining users without repeating the completed ones" do
    a, b, c = create_list(:user, 3, organisation: @organisation)

    PermissionUpdater.stubs(:perform_on)
    PermissionUpdater.stubs(:perform_on).with(b).raises(Redis::CannotConnectError, "connection refused").then.returns(nil)

    assert_raises(OrganisationUsersSuspender::Failure) { suspender.suspend }

    assert_enqueued_emails(2) { assert_equal 2, suspender.suspend }

    assert User.with_organisation(@organisation).all?(&:suspended?)
    [a, b, c].each { |user| assert_equal 1, bulk_suspension_events_for(user).size }
  end

  test "stops at the first failure when unsuspending and leaves the failing user unchanged" do
    a, b, c = create_list(:suspended_user, 3, organisation: @organisation, reason_for_suspension: @reason_for_suspension)

    PermissionUpdater.stubs(:perform_on)
    PermissionUpdater.stubs(:perform_on).with(b).raises(Redis::CannotConnectError, "connection refused")

    assert_raises(OrganisationUsersSuspender::Failure) { suspender.unsuspend }

    assert_not a.reload.suspended?
    assert b.reload.suspended?
    assert_equal @reason_for_suspension, b.reason_for_suspension
    assert c.reload.suspended?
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

  test "a second suspension run doesn't change anything with everybody already suspended" do
    create_list(:user, 2, organisation: @organisation)
    suspender.suspend

    count = nil
    assert_no_enqueued_emails { count = suspender.suspend }
    assert_equal 0, count
  end

  test "enqueues unsuspension notifications" do
    create_list(:suspended_user, 2, organisation: @organisation, reason_for_suspension: @reason_for_suspension)

    assert_enqueued_emails(2) { suspender.unsuspend }
  end

  test "a second unsuspension run doesn't change anything with everybody already unsuspended" do
    create_list(:suspended_user, 2, organisation: @organisation, reason_for_suspension: @reason_for_suspension)
    suspender.unsuspend

    count = nil
    assert_no_enqueued_emails { count = suspender.unsuspend }
    assert_equal 0, count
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

private

  def suspender
    OrganisationUsersSuspender.new(organisation: @organisation, reason_for_suspension: @reason_for_suspension)
  end

  def bulk_suspension_events_for(user)
    EventLog.where(uid: user.uid, event_id: EventLog::ACCOUNT_BULK_SUSPENDED.id)
  end
end
