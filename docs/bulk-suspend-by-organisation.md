# Suspend all users in an organisation

You might need to suspend all users in an organisation, and later unsuspend
them. You can do this by invoking rake tasks:

* `users:suspend_organisation_users`
* `users:unsuspend_organisation_users`

You must provide:

* The organisation slug, such as `department-for-education`
* A reason for the bulk suspension, such as `'Incident on 2001-02-03'`.

The reason will be recorded against each user and in their event log.
Unsuspension matches it exactly, so use the same string both times: a typo on
the way back means `0 user(s) unsuspended`, and nothing is resolved. Include the
date and a short description (`Incident on 2026-11-13`), and use a fresh reason
for each incident so you don't unsuspend people from an earlier one.

## Example

**Suspend**

Suspend all users of the Department for Education.

```sh
bundle exec rake "users:suspend_organisation_users['department-for-education', 'Incident on 2001-02-03']"
```

**Unsuspend**

Unsuspend the users later by providing the same organisation slug and reason.

```sh
bundle exec rake "users:unsuspend_organisation_users['department-for-education', 'Incident on 2001-02-03']"
```

## Suspension

This will suspend all users who belong to that organisation and who are not
already suspended.

For each user this revokes their API tokens, records an "account suspended in a
bulk job" event, pushes the change to every application they can sign in to,
forces them to re-authenticate, and emails them that their account has been
suspended (queued, so a delay in Notify doesn't hold up the run).

This includes the organisation's API users, so any integration using their
tokens stops working. Users who are already suspended are left alone, and their
original reason for suspension is kept.

## Unsuspension

This will unsuspend all users who belong to the given organisation and have been
suspended for exactly the given reason.

For each user this clears the suspension, resets their password, records an
"account unsuspended in a bulk job" event, pushes the change to every
application they can sign in to, and forces them to re-authenticate. Unlike
suspension, no email is sent.

Users suspended for any other reason are left suspended. Tokens revoked during
suspension stay revoked, so API integrations must obtain new tokens, and users
must use the "forgotten password" flow and sign in within seven days before the
inactivity rule suspends them again.

## Failure

Each user is processed independently, so one failure doesn't stop the run.
Failures are printed to stderr as `FAILED User ID <id> (...)` lines and the
task exits non-zero if there were any. To see who an ID is, open
`/users/<id>/edit`.

The failure message tells you what to do:

- "change did not persist; re-running the task will retry this user": re-run the
  task with the same arguments. Already processed users are skipped, so this is
  safe (it's idempotent).
- "change persisted but was not propagated; push manually": the change was
  applied in Signon but the user's applications weren't told. From a console,
  run `PermissionUpdater.perform_on(User.find(<id>))`. Re-running the task will
  _not_ fix this, because the user has already been persisted.
- "state unknown": the database was unreachable while reporting. Check the user.

The summary count isn't printed when there are failures. The FAILED lines are
the record.
