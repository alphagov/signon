require "test_helper"

class OrganisationUsersSuspenderTest < ActiveSupport::TestCase
  setup do
    @organisation = create(:organisation, slug: "department-under-attack")
    @reason_for_suspension = "Cyber attack on 2026-11-13"
  end

  subject do
    OrganisationUsersSuspender.new(
      slug: @organisation.slug,
      reason_for_suspension: @reason_for_suspension,
    )
  end

  should "suspend users who belong to the organisation" do
    user = create(:user, organisation: @organisation)

    subject.suspend

    user.reload

    assert user.suspended?
    assert_equal @reason_for_suspension, user.reason_for_suspension
  end

  should "not suspend users who belong to other organisations" do
    other_org = create(:organisation, slug: "department-not-affected")
    user = create(:user, organisation: other_org)

    subject.suspend

    user.reload

    assert_not user.suspended?
    assert_nil user.reason_for_suspension
  end

  should "not modify already suspended users in the organisation" do
    user = create(:suspended_user, organisation: @organisation)

    subject.suspend

    user.reload

    assert user.suspended?
    assert_not_equal @reason_for_suspension, user.reason_for_suspension
  end

  should "unsuspend users who belong to the organisation and were suspended for the given reason" do
    user = create(:suspended_user, organisation: @organisation, reason_for_suspension: @reason_for_suspension)

    subject.unsuspend

    user.reload

    assert_not user.suspended?
    assert_nil user.reason_for_suspension
  end

  should "not unsuspend users who belong to other organisations" do
    other_org = create(:organisation, slug: "department-not-affected")
    user = create(:suspended_user, organisation: other_org, reason_for_suspension: @reason_for_suspension)

    subject.unsuspend

    user.reload

    assert user.suspended?
    assert_equal @reason_for_suspension, user.reason_for_suspension
  end

  should "not unsuspend users who were suspended for a different reason" do
    user = create(:suspended_user, organisation: @organisation)

    subject.unsuspend

    user.reload

    assert user.suspended?
    assert_not_nil user.reason_for_suspension
  end

  should "return the count of users suspended" do
    count = 2
    create_list(:user, count, organisation: @organisation)

    assert_equal count, subject.suspend
  end

  should "return the count of users unsuspended" do
    count = 3
    create_list(:suspended_user, count, organisation: @organisation, reason_for_suspension: @reason_for_suspension)

    assert_equal count, subject.unsuspend
  end
end
