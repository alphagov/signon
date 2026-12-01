require "test_helper"

class ContentDataUsageTaskTest < ActiveSupport::TestCase
  setup do
    Signon::Application.load_tasks if Rake::Task.tasks.empty?
    $stdout.stubs(:write)

    @content_data = create(:application, name: "Content Data")
    @other_app = create(:application, name: "Other App")

    gds = create(:gds_organisation)
    dsit = create(:organisation, content_id: "c352c234-8083-47ec-8a4b-0edd45c31263")
    other_org = create(:organisation)

    gds_user = user_with_access(organisation: gds)
    sign_in(gds_user, 1.month.ago)

    user_with_access(organisation: dsit)

    cabinet_office = create(:organisation, content_id: "96ae61d6-c2a1-48cb-8e67-da9d105ae381")
    cabinet_office_user = user_with_access(organisation: cabinet_office)
    sign_in(cabinet_office_user, 1.week.ago)

    other_org_user = user_with_access(organisation: other_org)
    sign_in(other_org_user, 1.week.ago)
    sign_in(other_org_user, 2.weeks.ago)

    old_user = user_with_access(organisation: other_org)
    sign_in(old_user, 4.months.ago)

    no_org_user = user_with_access(organisation: nil)
    sign_in(no_org_user, 1.day.ago)
    sign_in(no_org_user, 1.day.ago, application: @other_app)

    suspended_user = user_with_access(organisation: other_org, suspended_at: 1.day.ago, reason_for_suspension: "Left")
    sign_in(suspended_user, 1.week.ago)

    user_with_access(organisation: other_org, invitation_sent_at: 1.day.ago, invitation_accepted_at: nil)
    user_with_access(organisation: other_org, invitation_sent_at: 1.month.ago, invitation_accepted_at: 1.week.ago)

    user_without_access = create(:user, organisation: other_org)
    sign_in(user_without_access, 1.week.ago)

    api_user = create(:api_user, organisation: other_org, with_signin_permissions_for: [@content_data])
    sign_in(api_user, 1.week.ago)
  end

  should "print counts of internal and external users as CSV" do
    rows = CSV.parse(run_report)

    assert_equal [nil, "External", "Internal", "Total"], rows[0]
    assert_equal ["Users currently with permission for Content Data", "4", "3", "7"], rows[1]
    assert_equal ["...of whom accessed Content Data in past 3 months", "2", "2", "4"], rows[2]
  end

  should "raise if the application cannot be found" do
    @content_data.update!(name: "Something else")

    error = assert_raises(RuntimeError) { run_report }
    assert_match(/Couldn't find application/, error.message)
  end

private

  def user_with_access(**attributes)
    create(:user, **attributes).tap { |user| user.grant_application_signin_permission(@content_data) }
  end

  def sign_in(user, time, application: @content_data)
    create(
      :event_log,
      event_id: EventLog::SUCCESSFUL_USER_APPLICATION_AUTHORIZATION.id,
      uid: user.uid,
      application:,
      created_at: time,
    )
  end

  def run_report
    Rake::Task["content_data_usage:report"].reenable
    output, = capture_io { Rake::Task["content_data_usage:report"].invoke }
    output
  end
end
