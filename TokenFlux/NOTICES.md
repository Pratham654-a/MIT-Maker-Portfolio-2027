# Third-party notices and credits

This file records the third-party credit and licence information for this candidate.
It preserves the earlier notice's information and does not add or change any licence.

- The project declares **MIT** in `package.json` and marks the package private. There
  is no `LICENSE` file in the snapshot; confirm authorship/authority and include a
  licence text before distributing.
- No dependency source trees or prebuilt dependencies are included in this candidate.
  Retain upstream notices and verify licence terms before distribution.
- Dependency versions and declared licences below come from the locked manifest and
  the installed packages during the 30 December 2026 verification. Full transitive
  identities are in `package-lock.json`.

## Direct dependencies

| Package | Version | Declared licence | Scope |
| --- | --- | --- | --- |
| js-tiktoken | 1.0.21 | MIT | runtime |
| lucide-react | 0.468.0 | ISC | runtime |
| react | 19.3.1 | MIT | runtime |
| react-dom | 19.3.1 | MIT | runtime |
| recharts | 3.11.3 | MIT | runtime |
| @eslint/js | 9.39.5 | MIT | development |
| @playwright/test | 1.66.1 | Apache-2.0 | development |
| @tailwindcss/vite | 4.3.5 | MIT | development |
| @types/node | 22.20.8 | MIT | development |
| @types/react | 19.3.4 | MIT | development |
| @types/react-dom | 19.3.0 | MIT | development |
| @vitejs/plugin-react | 5.2.0 | MIT | development |
| eslint | 9.39.5 | MIT | development |
| eslint-plugin-react-hooks | 5.2.0 | MIT | development |
| globals | 15.15.0 | MIT | development |
| tailwindcss | 4.3.5 | MIT | development |
| tsx | 4.23.16 | MIT | development |
| typescript | 5.7.3 | Apache-2.0 | development |
| typescript-eslint | 8.77.0 | MIT | development |
| vite | 8.4.5 | MIT | development |
| vitest | 3.2.7 | MIT | development |

## Attribution

- TokenFlux is credited to Pratham Patil in application metadata and footers.
- The snapshot preserves the author name while removing a personal URL from
  attribution metadata (`AUTHOR_URL` is empty). No production URL is included.
- ChatGPT, Codex and OpenCode assistance is recorded in the README and provenance.
  Codex preparation includes the D1 validation driver, design, CLI, analysis and
  recording; Pratham's reported role is algorithm ideas, selecting approaches,
  settings and examples, and checking results.
- FCFS and EDF are established public scheduling methods. PCADS is a project
  heuristic, not a validated production scheduler.

## Assets and data

- `public/favicon.svg` is the project's own favicon (contains only the SVG namespace).
- `benchmarks/master-b.json` and `evidence/*.csv` are synthetic simulation outputs;
  example hostnames and one example email in source/tests use reserved `.test` /
  `.example` / `.org` domains and are fictional.
- No third-party logos, production credentials, analytics identifiers or real user
  data are included.
