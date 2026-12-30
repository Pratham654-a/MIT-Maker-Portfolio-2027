# Provenance

## Source

- Project: VakilDesk (`vakildesk`, application version `1.0.0+1`, Android
  `applicationId com.vakildesk.vakildesk`)
- Source root: D1 corrected evaluation source snapshot
- Starting revision before the D1 changes:
  `84f1aa80a390e03eb579ef8453e380515b00ffca` (via the earlier review archive)
- Parent archive SHA-256 (from the original provenance note):
  `bfcc98c577b60d4d13703a8ab3f67d2e3235f2eb33c16e7223827d1a595aed8f`
- No Git metadata is included; the candidate is a selected source subset.

## Changes present in the D1 snapshot

The snapshot already included these D1 changes before this candidate was prepared:

1. **Comparison-only case-number helper** — `localCaseNumber(row)` in
   `lib/ecourts/services/case_directory.dart` joins a stored number and year for
   comparison only, preserving the stored representation. It is used by
   `MatchState.compare`, the workspace evidence comparison and sync conflict checks.
2. **Duplicate-demo guard** — `JudicialWorkspace.createDemo` checks
   `caseNumber`, `caseYear` and canonical court through the same helper before
   inserting fictional fixtures.
3. **D1 tests and exercise** — added `workflow.dart`, `test/d1_test.dart`, and the
   headless probes `replay.dart`, `proposal-probe.dart` and `base-probe.dart`.
4. **Test portability** — `test/master_c/c1_test.dart` resolves preview fonts via
   `FLUTTER_ROOT` and `WINDIR` instead of fixed paths; no assertion changes.

Earlier stages also included a comparison helper / identity-normalisation
proposal; the candidate contains the corrected D1 result only. The pre-change
overlays and diffs in `history/` are excluded working history.

## Changes made for this candidate

Only documentation and packaging changed:

1. Replaced the earlier packaging README with this candidate's README (accurate
   reproduction details, prior-record caveats and provenance).
2. Replaced the earlier notice and provenance files with `NOTICES.md` and this file.
3. Removed internal working notes, the comparison overlays `history/` and the
   earlier packaging README.
4. Regenerated `CONTENTS.sha256` for the candidate file set.

No Dart/Flutter source, SQLite schema/migration, test or probe logic was modified.

## Prior work vs 30 December 2026 verification

- **Before 30 December 2026:** application source, SQLite schema/migrations, tests
  and the D1 changes above, including the D1 exercise and probes. The snapshot
  records prior probe expectations (20/20 replay, 29/29 proposal-probe; earlier
  variant 19/20 then exit 255) and prior Flutter host-run claims.
- **30 December 2026 verification and packaging:** static audit of source, tests,
  manifests and assets; inspection of the demo video frames against code;
  preservation of unresolved Copilot attribution; packaging. Dart/Flutter were not
  installed, so no Dart/Flutter command was run and no prior result was
  re-verified. Android signing, wrapper binaries, launcher bitmaps and full Git
  history remain excluded.

## Boundaries

- Not published, pushed or submitted; no database or real court data was accessed.
- Synthetic evaluation fixtures only. No general privacy, OCR accuracy or live
  judicial-service claim is made.
