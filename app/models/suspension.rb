class Suspension
  include ActiveModel::Validations
  validates :reason_for_suspension, presence: true, if: :suspend

  attr_reader :suspend, :reason_for_suspension, :user, :initiator, :ip_address

  def initialize(suspend: nil, reason_for_suspension: nil, user: nil, initiator: nil, ip_address: nil)
    @suspend = suspend
    @reason_for_suspension = reason_for_suspension
    @user = user
    @initiator = initiator
    @ip_address = ip_address
  end

  def save
    return false unless valid?

    ActiveRecord::Base.transaction do
      if suspend
        user.suspend(reason_for_suspension) or raise ActiveRecord::RecordInvalid, user
      else
        user.unsuspend or raise ActiveRecord::RecordInvalid, user
      end

      EventLog.record_event(user, action, initiator:, ip_address:)
      PermissionUpdater.perform_on(user)
      ReauthEnforcer.perform_on(user)
    end
  end
  alias_method :save!, :save

  def suspended?
    suspend
  end

private

  def action
    if suspend
      EventLog::ACCOUNT_SUSPENDED
    else
      EventLog::ACCOUNT_UNSUSPENDED
    end
  end
end
