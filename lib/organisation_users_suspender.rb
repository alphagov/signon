class OrganisationUsersSuspender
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
      user.suspend(reason_for_suspension)
      ensure_state!(user, suspended: true)
      EventLog.record_event(user, EventLog::ACCOUNT_BULK_SUSPENDED, trailing_message: audit_context)

      PermissionUpdater.perform_on(user)
      ReauthEnforcer.perform_on(user)
      UserMailer.suspension_notification(user).deliver_later
    end
  end

  def unsuspend
    each_user(User.with_organisation(organisation).suspended.with_reason_for_suspension(reason_for_suspension)) do |user|
      user.unsuspend
      ensure_state!(user, suspended: false)
      EventLog.record_event(user, EventLog::ACCOUNT_BULK_UNSUSPENDED, trailing_message: audit_context)

      PermissionUpdater.perform_on(user)
      ReauthEnforcer.perform_on(user)
      # Do we want to send an email here?
    end
  end

private

  def each_user(scope)
    processed = 0
    failed = []

    scope.find_each do |user|
      yield user
      processed += 1
    rescue StandardError => e
      failed << { id: user.id, error: e.class.name, message: e.message, suspended: suspended_after_failure(user) }
    end

    Result.new(processed:, failed:)
  end

  def suspended_after_failure(user)
    user.reload.suspended?
  rescue StandardError
    "unknown"
  end

  def ensure_state!(user, suspended:)
    return if user.reload.suspended? == suspended

    raise ActiveRecord::RecordInvalid, user
  end

  def audit_context
    "organisation: #{organisation.slug}; reason: #{reason_for_suspension}"
  end
end
