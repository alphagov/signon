class InactiveUsersSuspender
  class Failure < StandardError
    attr_reader :processed

    def initialize(message, processed:)
      @processed = processed
      super(message)
    end
  end

  def self.run(io: $stdout)
    count = new.suspend
    io.puts "#{count} user(s) suspended because they had not logged in for more than #{User::SUSPENSION_THRESHOLD_PERIOD.inspect}"
  rescue Failure => e
    io.puts "#{e.processed} user(s) suspended before the failure because they had not logged in for more than #{User::SUSPENSION_THRESHOLD_PERIOD.inspect}"
    raise
  end

  def suspend
    count = 0

    inactive_users.find_each do |user|
      User.transaction do
        user.suspend(reason) or raise ActiveRecord::RecordInvalid, user

        EventLog.record_event(user, EventLog::ACCOUNT_AUTOSUSPENDED)

        PermissionUpdater.perform_on(user)
        ReauthEnforcer.perform_on(user)
        UserMailer.suspension_notification(user).deliver_later
      end

      count += 1
    rescue StandardError => e
      raise Failure.new("user #{user.id} - #{e.class}: #{e.message}", processed: count)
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
