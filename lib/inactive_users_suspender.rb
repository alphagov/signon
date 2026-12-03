class InactiveUsersSuspender
  class Failure < StandardError; end

  def suspend
    count = 0 

    inactive_users.find_each do |user|
      User.transaction do
        user.suspended_at = Time.current
        user.reason_for_suspension = reason
        user.save!(validate: false)

        user.revoke_all_authorisations

        PermissionUpdater.perform_on(user)
        ReauthEnforcer.perform_on(user)

        EventLog.record_event(user, EventLog::ACCOUNT_AUTOSUSPENDED)
        UserMailer.suspension_notification(user).deliver_later
      end

      count += 1
    rescue StandardError => e
      raise Failure, "user #{user.id} - #{e.class}: #{e.message}"
    end

    count
  end

private

  def inactive_users
    User.not_recently_unsuspended.last_signed_in_before(User::SUSPENSION_THRESHOLD_PERIOD.ago)
  end

  def reason
    "User has not logged in for #{User::SUSPENSION_THRESHOLD_PERIOD.inspect} since" \
    " #{(User::SUSPENSION_THRESHOLD_PERIOD + 1.day).ago.strftime('%d %B %Y')}"
  end
end
