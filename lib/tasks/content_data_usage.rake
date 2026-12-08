require "csv"

namespace :content_data_usage do
  desc "Print CSV counts of internal and external Content Data users (counts only, no personal data)"
  task :report, [:application] => :environment do
    raise "This report should be run in *staging* (not production)" if ENV["GOVUK_ENVIRONMENT"] == "production"

    name = "Content Data"
    application = Doorkeeper::Application.find_by(name: name)
    raise "Couldn't find application: '#{name}'" unless application

    internal_orgs = Organisation.where(
      content_id: [
        Organisation::GDS_ORG_CONTENT_ID,
        "c352c234-8083-47ec-8a4b-0edd45c31263", # DSIT (closed 2026-11-02, split into the following 3)
        "96ae61d6-c2a1-48cb-8e67-da9d105ae381", # Cabinet Office
        "d62ba2be-4ae5-4a9c-ac19-7c1dd197deea", # Department for Business, Innovation, Science and Trade
        "04efa5ed-5a59-40e2-be02-fbf105c94794", # Department for Digital, Culture, Media and Sport
      ],
    ).order(:name)

    row = lambda do |label, users|
      internal = users.where(organisation_id: internal_orgs.select(:id)).count
      total = users.count
      external = total - internal
      [label, external, internal, total]
    end

    has_pending_invitations = User.invited
    has_access = User.web_users.not_suspended.where.not(id: has_pending_invitations)
      .with_access_to_application(application)

    has_accessed_uids = EventLog.where(
      event_id: EventLog::SUCCESSFUL_USER_APPLICATION_AUTHORIZATION.id,
      application: application,
      created_at: 3.months.ago..,
    ).distinct.pluck(:uid)
    has_accessed = has_access.where(uid: has_accessed_uids)

    puts(CSV.generate do |csv|
      csv << [nil, "External", "Internal", "Total"]
      csv << row.call("Users currently with access to #{name}", has_access)
      csv << row.call("...of whom accessed #{name} in past 3 months", has_accessed)
      csv << []
      csv << ["Organisations counted as internal:"]
      internal_orgs.each { |organisation| csv << [" - #{organisation.name}"] }
    end)
  end
end
