require "test_helper"

class ContentDataUsageTaskTest < ActiveSupport::TestCase
  setup do
    Signon::Application.load_tasks if Rake::Task.tasks.empty?
    $stdout.stubs(:write)

    @content_data = create(:application, name: "Content Data")
    @gds = create(:gds_organisation, name: "Government Digital Service")
    @dsit = create(:organisation,
                   name: "Department for Science, Innovation and Technology",
                   content_id: "c352c234-8083-47ec-8a4b-0edd45c31263")
    @bist = create(:organisation,
                   name: "Department for Business, Innovation, Science and Trade",
                   content_id: "d62ba2be-4ae5-4a9c-ac19-7c1dd197deea")
    @other_org = create(:organisation)
  end

  should "print a CSV header row" do
    assert_equal [nil, "External", "Internal", "Total"], CSV.parse(run_report)[0]
  end

  context "counting users *with access* (external, internal, total)" do
    should "count a GDS user as internal" do
      user_with_access(organisation: @gds)

      assert_equal [0, 1, 1], counts[:access]
    end

    should "count a DSIT user as internal" do
      user_with_access(organisation: @dsit)

      assert_equal [0, 1, 1], counts[:access]
    end

    should "count a user in one of the departments DSIT was split into as internal" do
      user_with_access(organisation: @bist)

      assert_equal [0, 1, 1], counts[:access]
    end

    should "count a user in another organisation as external" do
      user_with_access(organisation: @other_org)

      assert_equal [1, 0, 1], counts[:access]
    end

    should "count a user with no organisation as external" do
      user_with_access(organisation: nil)

      assert_equal [1, 0, 1], counts[:access]
    end

    should "count a user who has accepted their invitation" do
      user_with_access(organisation: @other_org, invitation_sent_at: 1.month.ago, invitation_accepted_at: 1.week.ago)

      assert_equal [1, 0, 1], counts[:access]
    end

    should "not count a user with a pending invitation" do
      user_with_access(organisation: @other_org, invitation_sent_at: 1.day.ago, invitation_accepted_at: nil)

      assert_equal [0, 0, 0], counts[:access]
    end

    should "not count a suspended user" do
      user_with_access(organisation: @other_org, suspended_at: 1.day.ago, reason_for_suspension: "Left")

      assert_equal [0, 0, 0], counts[:access]
    end

    should "not count a user without access" do
      create(:user, organisation: @other_org)

      assert_equal [0, 0, 0], counts[:access]
    end

    should "not count an API user" do
      create(:api_user, organisation: @other_org, with_signin_permissions_for: [@content_data])

      assert_equal [0, 0, 0], counts[:access]
    end
  end

  context "counting users *who accessed* Content Data in the past 3 months (external, internal, total)" do
    should "count a user who signed in to Content Data" do
      user = user_with_access(organisation: @other_org)
      record_content_data_authorisation(user, at: 1.week.ago)

      assert_equal [1, 0, 1], counts[:accessed]
    end

    should "count a user who signed in to Content Data more than once only once" do
      user = user_with_access(organisation: @gds)
      record_content_data_authorisation(user, at: 1.week.ago)
      record_content_data_authorisation(user, at: 2.weeks.ago)

      assert_equal [0, 1, 1], counts[:accessed]
    end

    should "not count a user who last signed in to Content Data more than 3 months ago" do
      user = user_with_access(organisation: @other_org)
      record_content_data_authorisation(user, at: 4.months.ago)

      assert_equal [0, 0, 0], counts[:accessed]
    end

    should "not count a user who only signed in to another app" do
      user = user_with_access(organisation: @other_org)
      record_content_data_authorisation(user, at: 1.week.ago, application: create(:application))

      assert_equal [0, 0, 0], counts[:accessed]
    end

    should "not count a user who signed in but no longer has access" do
      user = user_with_access(organisation: @other_org, suspended_at: 1.day.ago, reason_for_suspension: "Left")
      record_content_data_authorisation(user, at: 1.week.ago)

      assert_equal [0, 0, 0], counts[:accessed]
    end
  end

  should "count a mix of users" do
    record_content_data_authorisation(user_with_access(organisation: @gds), at: 1.month.ago)
    user_with_access(organisation: @dsit)
    record_content_data_authorisation(user_with_access(organisation: @other_org), at: 1.week.ago)
    user_with_access(organisation: nil)
    user_with_access(organisation: @other_org, suspended_at: 1.day.ago, reason_for_suspension: "Left")

    assert_equal({ access: [2, 2, 4], accessed: [1, 1, 2] }, counts)
  end

  should "list the organisations counted as internal" do
    rows = CSV.parse(run_report)

    assert_equal(
      [
        [],
        ["Organisations counted as internal:"],
        [" - Department for Business, Innovation, Science and Trade"],
        [" - Department for Science, Innovation and Technology"],
        [" - Government Digital Service"],
      ],
      rows[3..],
    )
  end

  should "raise if the application cannot be found" do
    @content_data.update!(name: "Something else")

    error = assert_raises(RuntimeError) { run_report }
    assert_match(/Couldn't find application/, error.message)
  end

  should "raise if run in production" do
    ClimateControl.modify(GOVUK_ENVIRONMENT: "production") do
      error = assert_raises(RuntimeError) { run_report }
      assert_match(/not production/, error.message)
    end
  end

private

  def user_with_access(**attributes)
    create(:user, **attributes).tap { |user| user.grant_application_signin_permission(@content_data) }
  end

  def record_content_data_authorisation(user, at:, application: @content_data)
    create(
      :event_log,
      event_id: EventLog::SUCCESSFUL_USER_APPLICATION_AUTHORIZATION.id,
      uid: user.uid,
      application: application,
      created_at: at,
    )
  end

  def counts
    rows = CSV.parse(run_report)

    assert_equal "Users currently with access to Content Data", rows[1][0]
    assert_equal "...of whom accessed Content Data in past 3 months", rows[2][0]

    { access: rows[1][1..].map(&:to_i), accessed: rows[2][1..].map(&:to_i) }
  end

  def run_report
    Rake::Task["content_data_usage:report"].reenable
    output, = capture_io { Rake::Task["content_data_usage:report"].invoke }
    output
  end
end
