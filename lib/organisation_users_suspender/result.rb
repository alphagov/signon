class OrganisationUsersSuspender::Result
  attr_reader :processed, :failed

  def initialize(processed:, failed:)
    @processed = processed
    @failed = failed
  end

  def success? = failed.empty?

  def failure_details(suspending:)
    failed.map do |f|
      state = f[:suspended]
      persisted = state == "unknown" ? "unknown" : (state == suspending)

      guidance =
        case persisted
        when true then "change persisted but was not propagated; push manually: PermissionUpdater.perform_on(User.find(#{f[:id]}))"
        when false then "change did not persist; re-running this task will retry this user"
        else "state unknown (database unreachable?); check /users/#{f[:id]}/edit"
        end

      "FAILED User ID #{f[:id]} (#{f[:error]}: #{f[:message]}), #{guidance}"
    end
  end
end
