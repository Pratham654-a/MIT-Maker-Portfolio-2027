# Provenance

## Source

- Project: TokenFlux (`tokenflux` 2.1.0)
- Selected snapshot revision: `bf6453b37c32ac48653fff4308b66c844a4e4232`
- Parent archive SHA-256 (from the original provenance note):
  `b8a89a82a4e75865678f7986089a1c65907d5eab75a30d51bb2b7de44f9ddb18`
- No Git metadata is included. The original snapshot was selected before this review
  and already included the D1 validation additions (`paired.mjs`, `validate.mjs`,
  `demo.mjs`, `design.json`, `evidence/`).

## What this candidate changes

Only documentation and packaging metadata changed for the candidate:

1. Replaced the earlier packaging README with this candidate's README containing
   accurate reproduction steps, verification results, limits, credits and provenance.
2. Replaced the earlier packaging notice and provenance files with `NOTICES.md` and
   this `PROVENANCE.md`, preserving dependency identities, declared licences and
   credits.
3. Removed internal working notes that are not part of the source.
4. Changed the root package licence field from MIT to UNLICENSED in the portfolio package and lockfile. Dependency licences are unchanged.
5. Regenerated `CONTENTS.sha256` for the candidate file set.

No application source, scheduler code, tests, experiment design, evidence CSV or
benchmark file was modified. `AUTHOR_URL` was already empty in the selected snapshot
(part of the earlier review-time sanitisation, not a new change).

## Prior work vs 30 December 2026 verification

- **Before 30 December 2026:** application source, scheduler and finance modules,
  tests, and the D1 validation driver, design, CLI, evidence and holdout analysis
  (recorded as Codex preparation, with Pratham's reported algorithm ideas and
  choices).
- **30 December 2026 verification and packaging:** re-ran the headless checks and `compare.py`,
  compared fresh JSON outputs with the evidence CSVs, performed a fresh cached
  dependency install and app checks, scanned for sensitive data, and repackaged the
  candidate. No holdout tuning, seed changes or re-recording were done.

## Boundaries

- The original offline checks did not deploy the app or change repository visibility.
- The original `Source` folder and original working notes remain untouched and private.
- Synthetic simulation outputs only; no real savings, billing, user or production data.
