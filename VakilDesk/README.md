# VakilDesk — source candidate

> **Status: source candidate prepared 30 December 2026. Not published or released.**
> No redistribution licence is established; confirm authorship, dependency terms and
> distribution rights before sharing. Use only the synthetic evaluation flavour.

VakilDesk is a Flutter/Dart legal-practice workspace prototype. This candidate is
the corrected evaluation source snapshot (the "D1" snapshot) and contains the
Flutter application code, SQLite schema/migration logic, tests, Android
declarations, lockfile and headless verification probes. It demonstrates a bounded
workflow: a diary entry and a synthetic case-register snapshot disagree about a
hearing date; the advocate sees both values and any same-day clash, must give a
reason and explicitly approve, reject or defer; the decision is stored with the old
value, proposed value, reason and source, and survives reopening the database.
Nothing in this candidate contacts a court service or uses a real case, client or
diary.

## Layout

- `lib/` — Flutter application, SQLite database helper and migrations, diary
  extraction/import, synthetic case directory, judicial workspace/sync services,
  policies, screens, and the evaluation configuration.
- `test/` — unit, database, widget, migration and screen tests, including
  `test/d1_test.dart` (drives `workflow.dart` on disposable evaluation databases).
- `android/` — Android manifests and Gradle declarations; no signing keys, wrapper
  binaries, `local.properties` or launcher bitmaps are included.
- `workflow.dart` — D1 exercise used by `test/d1_test.dart`.
- `replay.dart`, `proposal-probe.dart`, `base-probe.dart`, `base.json` — headless
  probes that run without packages, Flutter or SQLite (see below).
- `pubspec.yaml`, `pubspec.lock` — locked dependency manifest.
- `CONTENTS.sha256` — regenerated candidate checksums.

Excluded from this candidate: the comparison overlays (`history/`), internal
working notes, the earlier packaging README, generated build files, signing or
local configuration, and the full Git history.

## Headless probes

Requires Dart 3.14.0; no package resolution is needed.

```sh
dart --disable-dart-dev --packages=base.json replay.dart
dart --disable-dart-dev --packages=base.json proposal-probe.dart
```

- `replay.dart` exercises diary parsing, synthetic register lookup, comparison
  (including split case number/year handling), refresh/failure policies and workload
  planning. The snapshot records **20/20 true checks** for this command.
- `proposal-probe.dart` checks the D1 comparison behaviour end to end in the probe
  harness. The snapshot records **29/29 true checks** for this command.
- `base-probe.dart` preserves the earlier comparison variant for regression
  comparison. The snapshot records that it reports **19/20 true checks and then
  throws (exit 255)**; it is not part of the normal passing checks and is not needed
  for reproduction of the corrected behaviour.

**These probe results were recorded in the earlier D1 snapshot. Dart/Flutter were
not installed in the 30 December 2026 verification environment, so they were not
re-run there.** Treat them as prior recorded expectations until reproduced.

## Native Flutter checks

Use a disposable directory. The snapshot records Flutter 3.50.1 with Dart 3.14.0,
a populated offline Pub cache and a trusted native SQLite host asset for
`sqflite_common_ffi`. Verify any host asset before use; do not allow an unapproved
network fetch. Never point the tests or app at a real practice or database.

```sh
flutter pub get --offline --enforce-lockfile
dart analyze lib test
flutter test --no-pub --concurrency=1 \
  test/case_directory_test.dart test/judicial_workspace_test.dart \
  test/judicial_sync_test.dart test/diary_migration test/d1_test.dart \
  test/master_a1_isolation_migration_test.dart test/workflow_lab_test.dart
```

`test/d1_test.dart` runs `workflow.dart` against disposable evaluation databases. It
checks the duplicate-demo guard, diary import and explicit association, rejected
unconfirmed import, duplicate receipt handling, a held review showing both dates,
blank-reason refusal, decision replay refusal, stored reason/old/new values,
database reopen, SQLite version 14 and integrity/foreign-key checks, and refreshed
conflict state. `test/master_c/c1_test.dart` resolves preview fonts through
`FLUTTER_ROOT` and `WINDIR`; preview generation was outside the selected checks.

Fresh Flutter/Pub/SQLite execution and a real Android launch were **not** verified
on 30 December 2026. The snapshot's earlier claimed runs are prior records, not
new evidence.

## What the workflow demonstrates (by code inspection)

- `lib/ecourts/services/case_directory.dart` (`localCaseNumber`, `MatchState.compare`)
  compares a stored split `caseNumber` + `caseYear` without changing the stored
  representation, while keeping party, court and linked-identity gates.
- `lib/judicial_workspace.dart` restricts the workspace to the synthetic evaluation
  database, creates fictional demo cases, links only after confirmation, holds the
  local value until a decision is made, lists conflicts and same-day hearing
  clashes, rejects blank reasons, refuses replayed or stale decisions, and stores
  the decision transactionally.
- `lib/judicial_sync_service.dart` and the refresh/failure policies govern synthetic
  refresh, conflict comparison and retry behaviour. No live court service exists in
  the snapshot; the register is a local synthetic fixture.

These observations come from reading the candidate code, not from a new runtime run
of Flutter in this review.

## AI assistance, credits and limits

- Pratham reports the problem definition, workflow decisions, testing and some
  edits. ChatGPT, Codex and OpenCode assistance was substantial across planning,
  code generation, debugging and documentation.
- Pratham reports occasional GitHub Copilot use. Individual commit trailers do not establish who operated the tool on a particular change.
- External legal-informatics feedback suggested the simulated workflow. Codex
  produced the D1 duplicate guard and tests during the earlier review; no personal
  authorship of those changes is claimed.
- This is an evaluation subset, not a production legal service. No general privacy,
  OCR accuracy, court-data accuracy, notification delivery or real-judicial-service
  claim is made. OCR/ML Kit, SQLite and Android runtime behaviour are unverified here.

## Licence and notices

`pubspec.yaml` sets `publish_to: 'none'`; no licence file is present and no right to
redistribute the app or its third-party dependencies is assumed. See
[NOTICES.md](NOTICES.md) and [PROVENANCE.md](PROVENANCE.md).
