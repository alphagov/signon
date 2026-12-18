class OrganisationUsersSuspender
  include ActiveModel::Validations

  validates :slug, :reason_for_suspension, presence: true
  validates :organisation, presence: { message: "not found" }, if: -> { slug.present? }

  attr_reader :slug, :reason_for_suspension

  def initialize(slug:, reason_for_suspension:)
    @slug = slug
    @reason_for_suspension = reason_for_suspension
  end

  def suspend
    validate!

    users.not_suspended.find_each.count do |user|
      Suspension.new(suspend: true, bulk: true, reason_for_suspension:, user:).save
    end
  end

  def unsuspend
    validate!

    users.suspended.with_reason_for_suspension(reason_for_suspension).find_each.count do |user|
      Suspension.new(suspend: false, bulk: true, reason_for_suspension:, user:).save
    end
  end

private

  def organisation
    @organisation ||= Organisation.find_by(slug:)
  end

  def users
    organisation.users
  end
end
