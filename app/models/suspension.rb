class Suspension
  include ActiveModel::Validations
  validates :reason_for_suspension, presence: true, if: -> { suspend || bulk }

  attr_reader :suspend, :reason_for_suspension, :user, :initiator, :ip_address, :bulk

  def initialize(suspend: nil, reason_for_suspension: nil, user: nil, initiator: nil, ip_address: nil, bulk: nil)
    @suspend = suspend
    @reason_for_suspension = reason_for_suspension
    @user = user
    @initiator = initiator
    @ip_address = ip_address
    @bulk = bulk
  end

  def save
    return false unless valid?

    if suspend
      user.suspend(reason_for_suspension)
    else
      user.unsuspend
    end

    EventLog.record_event(user, action, initiator:, ip_address:, trailing_message:)
    PermissionUpdater.perform_on(user)
    ReauthEnforcer.perform_on(user)
  end
  alias_method :save!, :save

  def suspended?
    suspend
  end

private

  def action
    if bulk
      suspend ? EventLog::ACCOUNT_BULK_SUSPENDED : EventLog::ACCOUNT_BULK_UNSUSPENDED
    else
      suspend ? EventLog::ACCOUNT_SUSPENDED : EventLog::ACCOUNT_UNSUSPENDED
    end
  end

  def trailing_message
    if bulk
      "bulk suspension - organisation: #{user.organisation.slug}, reason: #{reason_for_suspension}"
    end
  end
end
