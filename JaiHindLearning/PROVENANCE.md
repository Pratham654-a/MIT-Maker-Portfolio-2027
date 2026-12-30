# Provenance and candidate changes

## Source

- Project: Jai Hind Learning (`jai-hind-learning`)
- Original source revision: `978ac2d22526cdfe0e9733b9484388b773f4ca3b` (`978ac2d`)
- Branch at capture: `feat/batch9-3-integration`
- Snapshot captured: 30 December 2026 from a private local checkout, using tracked
  files only (`git archive`). Git metadata is not included in this candidate.
- Original repository: private, no public remote URL recorded in this candidate.

## Deliberately excluded from the candidate

- `.env` and any real credentials (the original checkout had only `.env.example`).
- Untracked working files (`AGENTS.md`, `supabase/.temp/`), private histories,
  build output, installed dependencies and test artifacts.
- `DEVELOPMENT_LOG.md`: the original internal development log, which mixes
  verification notes, branch history and references to private deployment settings.
  Its AI-assistance record is summarised in the candidate README and NOTICES.
- Production/origin URLs. The original metadata files pointed at a hosted preview
  origin; the candidate replaces those with `NEXT_PUBLIC_SITE_URL` (default
  `http://localhost:3000`).
- No school documents, scanned records, real student data, raw surveys or
  third-party organisation logos were present in the tracked source or added here.

## Changes made for this candidate

1. **Origin neutralisation** — added `lib/site.ts` and changed `app/layout.tsx`,
   `app/page.tsx`, `app/robots.ts`, `app/sitemap.ts`, `tests/secretary.spec.ts` and
   `.env.example` to use `NEXT_PUBLIC_SITE_URL` instead of an embedded hosted URL.
   No application behaviour, migration, policy or RPC was changed.
2. **Documentation** — replaced the original README with this candidate's README;
   added `PROVENANCE.md`, `NOTICES.md` and `verification/README.md`.
3. **Independent check** - added `verification/privacy-check.ts`, written during
   portfolio preparation (30 December 2026) with AI assistance. It is not part of
   the original repository's test suite and is labelled as a portfolio-preparation
   addition in its header and output. `verification` is excluded in `tsconfig.json`
   so the standalone script does not alter the application's type-check/build inputs.
   The local browser demo harness used to record the 31.7 s demo is not included in
   this candidate.

4. **Portfolio artwork** — The AI-assisted packaging step omitted two WebP illustrations and two screenshots and their documentation links and substituted the existing app icon in the landing and dashboard components. Earlier build results predate this cosmetic change.

5. **Package metadata** — The root npm package and lockfile mark this portfolio copy as `UNLICENSED`. Third-party terms are unchanged.

Everything else is the tracked source at `978ac2d` unchanged.

## Original work vs portfolio-preparation additions

- **Original project work (before portfolio preparation):** application code, migrations,
  existing tests, documentation, fictional captures, and the project's recorded
  AI-assisted development.
- **Portfolio-preparation work (30 December 2026):** the independent PGlite privacy
  script, the local browser demo harness, the 31.7 s silent attendance capture, the
  one-page process PDF, and these candidate packaging notes. These are clearly
  additions and must not be presented as part of the original build.

## What this candidate does not establish

The applicant confirms source-sharing permission. The snapshot does not
grant a licence (see NOTICES.md). Hosted deployment, real-time delivery, uploads
and real-school use remain unverified.
