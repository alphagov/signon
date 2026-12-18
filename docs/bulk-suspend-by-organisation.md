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
the way back means `0 user(s) unsuspended`, and nothing is resolved. An easy way
to make the reason string unique and more meaningful at the same time is to
include a date along with the description (e.g. `Cyber Incident on 2026-11-13`).

## Example

**Suspend**

Suspend all users of the Department for Education.

```sh
bundle exec rake "users:suspend_organisation_users[department-for-education, Cyber Incident on 2026-11-13]"
```

**Unsuspend**

Unsuspend the users later by providing the same organisation slug and reason.

```sh
bundle exec rake "users:unsuspend_organisation_users[department-for-education, Cyber Incident on 2026-11-13]"
```

A run that gets to the end prints how many users it changed, e.g.
`34 user(s) suspended`. A run that stops early prints only the error.

## Suspension

This will suspend all users who belong to the given organisation and who are not
already suspended.

For each user this revokes their API tokens, records an "account suspended in a
bulk job" event, pushes the change to their applications, and forces them to re-
authenticate. The task does not send any emails, as there should be separate
comms anyway.

Users who are already suspended are left alone, and their original reason for
suspension is kept.

## Unsuspension

This will unsuspend all users who belong to the given organisation and have been
suspended for exactly the given reason.

For each user this clears the suspension, resets their password, records an
"account unsuspended in a bulk job" event, pushes the change to their
applications, and forces them to re-authenticate. The task does not send any
emails, as there should be separate comms anyway.

Users suspended for any other reason are left suspended. Tokens revoked during
suspension stay revoked, so API integrations must obtain new tokens, and users
must use the "forgotten password" flow and sign in within seven days before the
inactivity rule suspends them again.
