# Pratham Patil | VakilDesk and TokenFlux

Three software prototypes that explore decisions under uncertainty. These are curated source snapshots. The three accompanying recordings are in my Maker Portfolio.

## [VakilDesk](VakilDesk/README.md) · 56 seconds

A fictional court update conflicts with a diary entry. The advocate reviews the dates, records a reason and can still see a scheduling conflict after refreshing. Start with the [source guide](VakilDesk/README.md) and search for DiaryImportService, RegistryCase.compare and JudicialWorkspace. The split-number import check is separate from the recording.

## [Jai Hind Learning](JaiHindLearning/README.md) · 32 seconds

A teacher marks attendance. Two parents request the same record, but only one is linked to the student. Review the [offline verification script](JaiHindLearning/verification/privacy-check.ts) and [run instructions](JaiHindLearning/verification/README.md). The video shows a separate local harness using fictional families. The school portal and live accounts are outside this test.

## [TokenFlux](TokenFlux/README.md) · 28 seconds at 2× playback

Compare three scheduling policies on the same synthetic tasks. From TokenFlux, run the following with Node.js 24.24.0 to reproduce the 60 holdout rows. No package installation is needed for this check.

```sh
node --permission --allow-fs-read=. validate.mjs --holdout
```

Compare the data array to [holdout.csv](TokenFlux/evidence/holdout.csv). The trade-off is 11.5 fewer deadline misses and about $0.1184 more per simulated workload for PCADS versus EDF. No production savings were measured.

## Credits

I initiated the projects, made code edits, occasionally used GitHub Copilot, chose the problems and features, reviewed AI-assisted work and requested changes. Codex generated substantial implementation and tests, including the PCADS logic and VakilDesk duplicate check. ChatGPT helped with planning and documentation. DeepSeek through OpenCode assisted the portfolio review. See each project's PROVENANCE.md and NOTICES.md for further attribution and limits.

## Rights

© 2026 Pratham Patil. All rights reserved for original work. See [portfolio rights](RIGHTS.md) and each project’s NOTICES.md for third-party terms.
