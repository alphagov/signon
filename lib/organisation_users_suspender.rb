class OrganisationUsersSuspender
  include ActiveModel::Validations

  validates :slug, :reason_for_suspension, presence: true
  validates :organisation, presence: { message: "not found" }, if: -> { slug.present? }

  attr_reader :reason_for_suspension, :slug

  def initialize(slug:, reason_for_suspension:)
    @slug = slug
    @reason_for_suspension = reason_for_suspension
  end

  def suspend
    validate!

    users.not_suspended.find_each { |user|
      Suspension.new(suspend: true,
                     reason_for_suspension:,
                     user:).save
    }.count
  end

  def unsuspend
    validate!

    users.suspended.with_reason_for_suspension(reason_for_suspension).find_each { |user|
      Suspension.new(suspend: false, user:).save
    }.count
  end

private

  def organisation
    @organisation ||= Organisation.find_by(slug:)
  end

  def users
    User.with_organisation(organisation)
  end
end
