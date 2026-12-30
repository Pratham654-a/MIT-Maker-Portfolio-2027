# TokenFlux — source candidate

> **Status: source candidate prepared 30 December 2026. Not published.**
> Distribution, visibility and licence clearance require the author's confirmation.
> This candidate carries the source, engine and evidence unchanged from the snapshot.

TokenFlux is a browser-only React and TypeScript prototype for exploring how
scheduling policies affect deadline misses and simulated token costs under synthetic
workloads. It includes an interactive simulation UI (Vite, Recharts, js-tiktoken) and
a dependency-free Node runner for the scheduling engine.

The source snapshot is derived from revision
`bf6453b37c32ac48653fff4308b66c844a4e4232` with selected review-time sanitisation of
personal URL metadata and attribution wording; no Git history is included. The
snapshot contains the D1 validation additions (`paired.mjs`, `validate.mjs`,
`demo.mjs`, `design.json`, `evidence/`). See [PROVENANCE.md](PROVENANCE.md).

## Repository layout

- `src/engine/` — deterministic workload generation, scheduler model, FCFS/EDF/PCADS
  algorithms, simulation, finance, validation and recommendation modules.
- `src/pages/`, `src/components/`, `src/store/`, `src/workers/` — browser UI.
- `tests/` and `tests/e2e/` — Vitest unit suites and Playwright browser specs.
- `paired.mjs`, `validate.mjs`, `demo.mjs`, `design.json`, `evidence/` — headless
  validation and the frozen twenty-seed holdout experiment.
- `benchmarks/master-b.json` — earlier synthetic benchmark output kept from the snapshot.
- `CONTENTS.sha256` — checksums of this candidate's files (regenerated for the candidate).

## Headless engine checks (no dependency install required)

Use Node.js 26.15.0 from the candidate root. The engine `.mjs` runners load the
TypeScript engine directly with Node's type-stripping and `--permission`, and emit JSON
to stdout (configuration or experimental warnings go to stderr).

```sh
node --permission --allow-fs-read=. paired.mjs
node --permission --allow-fs-read=. validate.mjs
node --permission --allow-fs-read=. validate.mjs --holdout
node --permission --allow-fs-read=. demo.mjs --quick
```

- `paired.mjs` emits 108 rows (30 standard seeds plus `half` and `double` capacity
  cases, each under FCFS, EDF and PCADS) and repeats each run to check determinism.
- `validate.mjs` emits 180 rows (twelve groups × five exploratory seeds × three policies).
- `validate.mjs --holdout` emits 60 rows (twenty frozen holdout seeds × three policies).
- `demo.mjs` runs the holdout again and prints a paced 56-second summary; `--quick`
  omits reading pauses. The pauses do not measure performance.

The JSON `data` arrays match `evidence/replay.csv`, `evidence/explore.csv` and
`evidence/holdout.csv` by `group`, `seed` and `algorithm`, and `evidence/means.csv`
recomputes from them (see "Verification record" below).

## Full application checks

Inspect the lockfile and advisory status before installing in a fresh disposable
environment. Do not install or run untrusted lifecycle scripts.

```sh
npm ci
npm run typecheck
npm run lint
npm test -- --maxWorkers=1 --minWorkers=1
npm run build
npm run dev      # local preview only
```

`npm run test:e2e` requires Playwright browsers and a local production preview; review
`playwright.config.ts` before use. The browser suite was not run on 30 December 2026.

## Verification record (30 December 2026)

Run in a disposable copy from this snapshot on Windows 11 with Node `v26.15.0`:

| Check | Result |
| --- | --- |
| `paired.mjs` | exit 0, 108 rows; all 2,376 comparable cells match `evidence/replay.csv` |
| `validate.mjs` | exit 0, 180 rows; all 4,680 comparable cells match `evidence/explore.csv` |
| `validate.mjs --holdout` | exit 0, 60 rows; all 1,560 comparable cells match `evidence/holdout.csv` |
| `demo.mjs --quick` | exit 0; holdout summary reproduced |
| `evidence/means.csv` | 48 rows recomputed from JSON outputs; 528 cells match |
| Fresh `npm ci --offline --ignore-scripts` (cached packages) | exit 0 |
| `npm run typecheck`, `npm run lint` | exit 0 |
| `npm test -- --maxWorkers=1 --minWorkers=1` | 13 files, 173 tests passed |
| `npm run build` | exit 0 (Vite reported a chunk-size warning only) |
| `npm audit --offline` | 0 vulnerabilities reported from cached/offline data |
| Separate review script `compare.py` (not included in this candidate) | 60 rows matched on seed, fewer misses, extra USD, extra completions; means `11.5`, `0.118381`, `5.15` |

Not verified: live deployment, browser e2e tests, real token billing or prompt
caching, production workloads, savings claims, or a fresh online advisory check.
`npm audit --offline` may use cached advisory data; re-run online before release.

### Holdout result (frozen design, no tuning or exclusion)

| Policy | Mean simulated bill (USD) | Mean completed | Mean misses |
| --- | ---: | ---: | ---: |
| FCFS | 22.2653 | 1203.80 | 104.40 |
| EDF | 22.2052 | 1201.55 | 101.95 |
| PCADS | 22.3236 | 1206.70 | 90.45 |

PCADS vs EDF: **+$0.1184 simulated bill, +5.15 completions, −11.50 misses** per
workload; strict PCADS/EDF service matches were 0 of 20. FCFS and EDF are established
scheduling methods; PCADS is a project heuristic. The objective is lower-is-better
under chosen weights, and lower bill alone does not mean fewer missed deadlines.
All values are synthetic simulation outputs, not measured savings.

## Model and data limits

Workloads are synthetic and deterministic. Each task may consume tokens across
attempts; rejected tasks are a subset of failed tasks; misses include every task
that never finished. Prepaid capacity expires each hour and paid overflow is possible.
Costs are illustrative inputs (prepaid price plus overflow price), not billing data.
The exploratory sample (seeds `20260417`–`20260421`) overlaps the standard replay;
`design.json` freezes the separate twenty-seed holdout. No production demand, prompt
caching, batch discount, real savings or benchmarking claim is established.

## AI assistance and credits

- Project creator: Pratham Patil. The project reports that he described algorithm
  ideas and selected approaches, settings and examples, and checked examples.
- ChatGPT assisted with formulation, planning and debugging.
- Codex implemented substantial portions, including scheduling algorithms, tests and
  the D1 validation driver, design, CLI, analysis and recording.
- OpenCode assisted development across the portfolio.
- FCFS (first come, first served) and EDF (earliest deadline first) are established
  methods; do not attribute them as original inventions.
- Tool or commit names do not establish manual authorship of any individual line;
  the applicant must confirm the personal-decision wording used in any application.

## Licence and notices

`package.json` declares MIT for the project, but the snapshot contains no `LICENSE`
file; confirm authority and add an appropriate licence text before publication.
Third-party dependencies remain under their own licences — see [NOTICES.md](NOTICES.md).
No dependency source trees or `node_modules` are bundled.
