# Verification additions

This folder contains checks added during portfolio preparation on
30 December 2026. They are not part of the original Jai Hind Learning repository.

## privacy-check.ts

An independent, offline privacy-boundary check for the attendance and
family-messaging data paths at commit `978ac2d`.

- Uses PGlite (PostgreSQL WASM) in memory and applies all seven repository
  migrations in order.
- Seeds only invented people: one synthetic school, a teacher, two unrelated
  families (linked parent + student each) and an other-school teacher.
- Runs each query or RPC inside a transaction as `role authenticated` with a
  synthetic JWT subject, so PostgreSQL grants, RLS policies and RPC authorization
  are exercised rather than mocked.
- Checks: schema/RLS grants, teacher attendance write, linked parent sees the same
  record and notification, unrelated parent gets 0 rows and `42501` on mark-read,
  parent writes rejected, cross-school teacher denied, students scoped, reasoned
  correction + audit visibility, family-room provisioning/send/read, unrelated
  parent and student denials, and messenger signal RLS.
- Run from the candidate root (tsx and @electric-sql/pglite are dev dependencies):

  ```sh
  npx tsx verification/privacy-check.ts verification-output.json
  ```

- Exit code is non-zero if any check fails. Output includes source file line
  references for each check.

## Not included here

The local browser harness used to record the 31.7 s demo, its screenshots, the
rendered process PDF and the recording itself are kept outside this candidate.
The harness is not the hosted school portal and is not part of the application.
The opt-in Playwright suite in `tests/` requires installed browsers and is
separate from this check.
