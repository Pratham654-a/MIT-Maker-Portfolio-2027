# Pratham Patil | VakilDesk, Jai Hind Learning and TokenFlux

Three software prototypes that explore decisions under uncertainty. These are curated source snapshots. The three accompanying recordings are in my Maker Portfolio.

## [VakilDesk](VakilDesk/README.md) · 56 seconds

A fictional court update conflicts with a diary entry. The advocate reviews the dates, records a reason and can still see a scheduling conflict after refreshing. Follow the decision from [JudicialWorkspace.decide](VakilDesk/lib/judicial_workspace.dart) to the [review history test](VakilDesk/test/judicial_workspace_test.dart). The test defers a change, rejects a stale approval, reloads the record and verifies the history after reopening the database. The split-number import check is separate from the recording.

## [Jai Hind Learning](JaiHindLearning/README.md) · 32 seconds

A teacher marks attendance. Two parents request the same record, but only one is linked to the student. Review the [offline verification script](JaiHindLearning/verification/privacy-check.ts) and [run instructions](JaiHindLearning/verification/README.md). The current check also lists attendance as each parent without a student filter. This catches a case where a direct lookup works correctly but a full list exposes an extra row. The video shows a separate local harness using fictional families. The school portal and live accounts are outside this test.

## [TokenFlux](TokenFlux/README.md) · 28 seconds at 2× playback

Compare three scheduling policies on the same synthetic tasks. The [experiment design](TokenFlux/design.json) specifies a lower weighted score as the primary target. On 20 held-out workloads, PCADS scored better than earliest deadline first (EDF) each time. It cost more on average.

| Mean per synthetic workload | First come, first served | EDF | PCADS |
|---|---:|---:|---:|
| Weighted score ↓ | 0.158918 | 0.158631 | 0.155372 |
| Missed deadlines | 104.40 | 101.95 | 90.45 |
| Completed requests | 1203.80 | 1201.55 | 1206.70 |
| Simulated bill (USD) | 22.265273 | 22.205207 | 22.323588 |

**Where EDF won.** In the separate [exploratory table](TokenFlux/evidence/explore.csv), filter for group `standard` and seed `20260421`. PCADS missed 25 deadlines versus 23 for EDF and cost $15.561777 versus $15.553326. That example is a reason to test a new workload before choosing a policy. These simulations cannot establish production savings.

### Reproduce the comparison

From the repository root with Node.js 24.24.0 and Python 3.9+ (no package install required):

```sh
python -B TokenFlux/test_verify.py
python -B TokenFlux/verify.py
```

The [verifier](TokenFlux/verify.py) runs the engine and compares every field against 108 replay, 180 exploratory and 60 [holdout rows](TokenFlux/evidence/holdout.csv). It checks that the three policies share the same workload hash per group and seed. This tests reproducibility. It does not independently validate the engine’s assumptions.

## Credits

I initiated the projects, made code edits, occasionally used GitHub Copilot, chose the problems and features, reviewed AI-assisted work and requested changes. Codex generated substantial implementation and tests, including the PCADS logic and VakilDesk duplicate check. ChatGPT helped with planning and documentation. DeepSeek through OpenCode assisted the portfolio review. OpenAI Codex also drafted the replay verifier, its tests, the reciprocal family check and this review guide during portfolio preparation. See each project's PROVENANCE.md and NOTICES.md for further attribution and limits.

## Rights

© 2026 Pratham Patil. All rights reserved for original work. See [portfolio rights](RIGHTS.md) and each project’s NOTICES.md for third-party terms.
