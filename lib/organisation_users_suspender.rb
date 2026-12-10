class OrganisationUsersSuspender
  class Failure < StandardError
    attr_reader :processed

    def initialize(message, processed:)
      @processed = processed
      super(message)
    end
  end

  PAST_TENSE = { suspend: "suspended", unsuspend: "unsuspended" }.freeze

  def self.run(action, slug, reason, io: $stdout)
    count = from(slug, reason).public_send(action)
    io.puts "#{count} user(s) #{PAST_TENSE.fetch(action)}"
  rescue Failure => e
    io.puts "#{e.processed} user(s) #{PAST_TENSE.fetch(action)} before the failure"
    raise
  end

  def self.from(slug, reason_for_suspension)
    raise ArgumentError, "Organisation slug required" if slug.blank?
    raise ArgumentError, "Reason required" if reason_for_suspension.blank?

    organisation = Organisation.find_by(slug:)
    raise ArgumentError, "Organisation not found" unless organisation

    new(organisation:, reason_for_suspension:)
  end

  attr_reader :organisation, :reason_for_suspension

  def initialize(organisation:, reason_for_suspension:)
    @organisation = organisation
    @reason_for_suspension = reason_for_suspension
  end

  def suspend
    each_user(User.with_organisation(organisation).not_suspended) do |user|
      user.suspend(reason_for_suspension) or raise ActiveRecord::RecordInvalid, user

      EventLog.record_event(user, EventLog::ACCOUNT_BULK_SUSPENDED, trailing_message: audit_context)

      PermissionUpdater.perform_on(user)
      ReauthEnforcer.perform_on(user)
      UserMailer.suspension_notification(user).deliver_later
    end
  end

  def unsuspend
    each_user(User.with_organisation(organisation).suspended.with_reason_for_suspension(reason_for_suspension)) do |user|
      user.unsuspend or raise ActiveRecord::RecordInvalid, user

      EventLog.record_event(user, EventLog::ACCOUNT_BULK_UNSUSPENDED, trailing_message: audit_context)

      PermissionUpdater.perform_on(user)
      ReauthEnforcer.perform_on(user)
      UserMailer.unsuspension_notification(user).deliver_later
    end
  end

private

  def each_user(scope)
    processed = 0

    scope.find_each do |user|
      User.transaction { yield user }
      processed += 1
    rescue StandardError => e
      raise Failure.new("user #{user.id} - #{e.class}: #{e.message}", processed:)
    end

    processed
  end

  def audit_context
    "organisation: #{organisation.slug}; reason: #{reason_for_suspension}"
  end
end
