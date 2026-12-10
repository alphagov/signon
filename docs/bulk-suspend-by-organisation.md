# Suspend all users in an organisation

You might need to suspend all users in an organisation, and later unsuspend
them. You can do this by invoking the following rake tasks:

* `users:suspend_organisation_users`
* `users:unsuspend_organisation_users`

You must provide:

* The organisation slug, such as `department-for-education`
* A reason for the bulk suspension, such as `Incident on 2001-02-03`.

The reason will be recorded against each user and in their event log.
Unsuspension matches it exactly, so use the same string both times: a typo on
the way back means `0 user(s) unsuspended`, and nothing is resolved. Include the
date and a short description (`Incident on 2026-11-13`), and use a fresh reason
for each incident so you don't unsuspend people from an earlier one.

Only run one instance of a task at a time. Two runs for the same organisation at
once can pick up the same user, who would then get two emails and two event log
entries.

## Example

**Suspend**

Suspend all users of the Department for Education.

```sh
bundle exec rake "users:suspend_organisation_users[department-for-education, Incident on 2001-02-03]"
```

**Unsuspend**

Unsuspend the users later by providing the same organisation slug and reason.

```sh
bundle exec rake "users:unsuspend_organisation_users[department-for-education, Incident on 2001-02-03]"
```

A run that gets to the end prints how many users it changed, e.g.
`34 user(s) suspended`. A run that stops early prints only the error (see
"If a run stops early" below).

## Suspension

This will suspend all users who belong to that organisation and who are not
already suspended.

For each user this revokes their API tokens, records an "account suspended in a
bulk job" event, pushes the change to their applications (see "Pushes to
applications" below), forces them to re-authenticate, and emails them that their
account has been suspended.

Users who are already suspended are left alone, and their original reason for
suspension is kept.

## Unsuspension

This will unsuspend all users who belong to the given organisation and have been
suspended for exactly the given reason.

For each user this clears the suspension, resets their password, records an
"account unsuspended in a bulk job" event, pushes the change to their
applications (see "Pushes to applications" below), forces them to
re-authenticate, and emails them that their account is no longer suspended and
how to reset their password to sign in again.

Users suspended for any other reason are left suspended. Tokens revoked during
suspension stay revoked, so API integrations must obtain new tokens, and users
must use the "forgotten password" flow and sign in within seven days before the
inactivity rule suspends them again.

## Pushes to applications

For each application the user can sign in to, Signon queues two background jobs:
one that sends the user's updated details to the application, and one that asks
it to end the user's session. Like the emails, these are queued, so a slow
Notify or a slow application doesn't hold up the run.

Signon only queues the jobs for applications that have "Send push updates to
this app" ticked on their page in Signon (it's on by default). The application
only acts on them if it implements Signon's user update and reauth endpoints,
which gds-sso provides. A push that fails is retried in the background and
doesn't stop the run.

## If a run stops early

Each user's changes are made as one unit: the suspension or unsuspension, the
event log entry, and the queueing of the pushes and the email only count as done
when all of them succeed for that user. The pushes and the email themselves then
run in the background, so a failure there is retried on its own. It doesn't roll
back the change.

If anything fails, the task stops at that user, undoes all of their changes,
and exits non-zero. Users handled before that point are complete. The failing
user, and everyone after them, are untouched.

The error names the user and the underlying problem, and rake prints the
original error underneath it:

```
rake aborted!
OrganisationUsersSuspender::Failure: user 1234 - Redis::CannotConnectError: connection refused
...
Caused by:
Redis::CannotConnectError: connection refused
```

To resolve it:

1. Fix the cause. A `Validation failed` error means something is wrong with that
   user's record (e.g. a blank name); correct it at `/users/<id>/edit`. A Redis
   or database error means a service is down; wait for it to come back.
2. Re-run the task with the same arguments. Users who were handled before are
   skipped, so they are not changed, logged or emailed twice. The run carries on
   from the user that failed.

The count is only printed when a run completes. To see who a stopped run did
suspend, look for "Account suspended in a bulk job" entries in those users'
event logs (`/users/<id>/event_logs`).
