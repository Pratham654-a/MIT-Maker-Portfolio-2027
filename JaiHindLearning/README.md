# Jai Hind Learning

Portfolio snapshot based on 978ac2d. The applicant confirms permission to share the source. The review copy uses the existing app icon in place of decorative artwork. The recorded test exercises the database independently of the production UI.

Jai Hind Learning is a Next.js and TypeScript school learning workspace with a
fictional browser demo (`/demo`) and a separate authenticated school workspace
(`/school`) backed by Supabase Auth, PostgreSQL and row-level security. The school
workspace covers learning, assignments, curriculum, community, attendance and
administration, the Classroom Secretary, and School Messenger.

The application code is the work of Pratham Patil with the AI assistance recorded
in the original repository's development log. This candidate is a cleaned snapshot
of commit `978ac2d22526cdfe0e9733b9484388b773f4ca3b` on `feat/batch9-3-integration`;
it is not a new release. See [PROVENANCE.md](PROVENANCE.md) for the exact differences
from that snapshot.

## What is in this candidate

- `app/`, `components/`, `lib/` — Next.js App Router pages, API routes, UI and shared logic.
- `supabase/migrations/` — seven ordered PostgreSQL migrations (schema, grants, RLS,
  RPCs and private-schema functions).
- `tests/` — PGlite database/authorization tests and Playwright browser specs.
- `docs/messenger.md` — Messenger documentation.
- `verification/privacy-check.ts` - an independent 15-check privacy script added during
  portfolio preparation (see below). It is not part of the original test suite.
- `package.json` and `package-lock.json` — locked dependency set.
- `.env.example` — blank configuration template. No real keys, `.env` files or
  production URLs are included.

Not included: `.env` files, real credentials, production database URLs, school
documents, real student or staff records, logos of third-party organisations,
`node_modules`, `.next` build output, and the original repository's development log.

## Requirements

- Node.js 22 or newer (the 30 December 2026 checks ran Node `v26.15.0` on Windows 11).
- npm with the checked-in `package-lock.json`.
- No hosted Supabase project, Docker, or credentials are needed for the unit,
  type, lint, build or privacy checks below.

## Reproduce

Run from the candidate root:

```sh
npm ci
npm test                          # 37 PGlite tests, offline once installed
npx tsc --noEmit
npm run lint
npm run build
npx tsx verification/privacy-check.ts verification-output.json
```

The privacy script applies all seven real migration files to an in-memory PGlite
(PostgreSQL WASM) database, creates only synthetic people (one teacher, two
unrelated families and an other-school teacher), then acts as each person with
`SET LOCAL ROLE authenticated` and a synthetic JWT subject. It checks attendance
visibility through RLS policies and RPCs, correction auditing, and family-room
message privacy. It prints one PASS/FAIL line per check and writes JSON.

To run the fictional browser demo locally:

```sh
npm run dev
# open http://localhost:3000/demo and http://localhost:3000/demo/messenger
```

The authenticated `/school` workspace requires a Supabase project, `npm run build`,
and the variables documented in `.env.example` and the project documentation. Use
disposable fictional accounts only. Never add a service-role key to the app.
`NEXT_PUBLIC_SITE_URL` defaults to `http://localhost:3000` and is used for canonical
links, `robots.txt` and `sitemap.xml`; no production origin is embedded.

## Verification record for this candidate

Recorded on 30 December 2026:

| Check | Result |
| --- | --- |
| `npm test` at `978ac2d` | 37 passed, 0 failed |
| `npx tsc --noEmit` | passed |
| `npm run lint` | passed |
| `npm run build` | passed |
| `verification/privacy-check.ts` | 15/15 checks passed |
| Candidate re-check after URL neutralisation (`npm ci --offline`, tests, typecheck, lint, build, privacy script) | 37/37 tests passed; typecheck, lint and build passed; 15/15 privacy checks passed |

Not verified on 30 December 2026: hosted Supabase Auth/PostgREST, real-time
delivery, browser uploads, multi-device behaviour, the opt-in Playwright browser
suite (browsers were not installed for the full suite), and any real-school use.
The PGlite checks exercise PostgreSQL policies and RPCs; they do not prove a hosted
deployment. See `docs/messenger.md` for the project's own limits.

## AI assistance and provenance

The original project records assistance from Codex and GitHub Copilot CLI across
implementation, migrations, tests, review and documentation. This candidate's
README, notices and provenance notes were prepared during portfolio preparation
with AI assistance; `verification/privacy-check.ts` was written then. Those
additions are distinct from the project's earlier work.

## Licence and permissions

The applicant confirms permission to share this source. No general reuse licence is included. Dependency licences are listed in [NOTICES.md](NOTICES.md).
