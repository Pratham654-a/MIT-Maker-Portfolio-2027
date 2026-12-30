import { BookOpen, Calculator, Cpu, FlaskConical, LineChart, ShieldCheck } from 'lucide-react';
import { ALGORITHMS } from '../engine/scheduler/model';
import { FORECAST_METHODS } from '../engine/forecast';
import { PRICING_DISCLAIMER } from '../engine/finance';
import { MODE_DESCRIPTIONS } from '../engine/optimizer';
import { REPORT_LIMITATIONS } from '../engine/export';
import { APP_VERSION, AUTHOR } from '../engine/version';
import { Badge, Disclosure, PageHeader, Panel, ProvenanceBadge, TableWrap } from '../components/ui';

const PROVENANCE_ROWS = [
  {
    kind: 'measured' as const,
    title: 'Measured directly in this browser',
    items: [
      'Tokenizer token counts from bundled js-tiktoken ranks (cl100k_base and o200k_base).',
      'Character, word, line and whitespace-edit counts in the Token Optimiser.',
      'Algorithm compute time (performance.now wall clock) inside the Web Worker — device- and load-dependent.',
      'Benchmark wall time and worker progress counters.',
    ],
  },
  {
    kind: 'simulated' as const,
    title: 'Computed by deterministic simulation models',
    items: [
      'Synthetic task populations: arrival bucket, token demand, priority, deadline, flexibility, category, base failure probability.',
      'Bucket prepaid capacity allocation, fixed-utilisation reservation and capacity expiry.',
      'Per-bucket schedules, token consumption, overflow tokens, unused prepaid tokens, retries and task outcomes.',
      'Failure events (capacity reduction, demand spike, temporary-failure window, resource exhaustion).',
      'Forecast predictions, holdout error metrics and predicted capacity overload/unused capacity.',
      'Savings versus FCFS and objective values (all derived from simulated metrics).',
    ],
  },
  {
    kind: 'estimated' as const,
    title: 'Estimated from illustrative user-editable assumptions',
    items: [
      'Prompt input-cost savings = tokens saved × input price per million (excludes output tokens and quality effects).',
      'Scheduling cost estimates = prepaid fixed cost + overflow tokens × overflow price per million.',
      'Avoided overflow expenditure, total cost savings, relative savings and combined-savings illustrations.',
    ],
  },
];

export default function Methodology() {
  return (
    <div className="fade-in">
      <PageHeader
        title="Methodology"
        description="How every number in TokenFlux is produced, what is measured versus simulated versus estimated, the exact boundaries of each model, and why some outputs are deliberately reported as N/A."
        badge={<Badge tone="cyan">Version {APP_VERSION}</Badge>}
      />

      <div className="grid gap-3 lg:grid-cols-3">
        {PROVENANCE_ROWS.map((row) => {
          const Icon = row.kind === 'measured' ? Cpu : row.kind === 'simulated' ? FlaskConical : Calculator;
          return (
            <Panel
              key={row.kind}
              title={
                <span className="flex items-center gap-2">
                  <Icon size={14} className="text-accentstrong" /> {row.title}
                </span>
              }
              actions={<ProvenanceBadge kind={row.kind} />}
            >
              <ul className="list-disc space-y-1.5 pl-4 text-[12.5px] leading-relaxed text-muted">
                {row.items.map((item) => (
                  <li key={item}>{item}</li>
                ))}
              </ul>
            </Panel>
          );
        })}
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel title="End-to-end research pipeline" subtitle="Each stage is a pure, deterministic engine module with unit tests; the UI only supplies inputs and renders outputs.">
          <ol className="flex flex-col gap-2 text-[12.5px] leading-relaxed text-muted">
            {[
              ['1 · Prompt layer', 'Deterministic structural optimisation (whitespace, exact duplicates, opt-in boilerplate) with protected regions. Real tokenizer counts before/after; input-cost illustration uses the editable input price. Semantic equivalence is not claimed.'],
              ['2 · Workload generation', 'Mulberry32 seeded PRNG produces a deterministic task population. Capacity is distributed across buckets by uniform, front-loaded, back-loaded or peak-weighted profiles, then fixed utilisation is reserved per bucket.'],
              ['3 · Shared scenario', 'Demand-spike events scale task tokens; capacity-reduction and exhaustion events shrink or zero bucket capacity; temporary-failure events raise per-attempt failure probability inside their window. Every algorithm receives the same prepared scenario.'],
              ['4 · Scheduler simulation', 'Bucket-by-bucket preemptive allocation. Prepaid capacity expires at bucket end; overflow is charged immediately. Each attempt consumes its scheduled tokens; failed attempts are retried with bounded exponential backoff, each retry consuming its tokens again.'],
              ['5 · Metrics & objective', 'Cost, tokens, overflow, unused prepaid, completion, deadline compliance, waiting, retries and failure statistics are computed from the simulation. A normalised weighted objective is reported for every algorithm.'],
              ['6 · Aggregation & evidence', 'Per-seed results are aggregated across seeds (mean, median, sample std, min, max). Savings are signed. UI badges, exports and the report label measured, simulated and estimated quantities.'],
            ].map(([title, body]) => (
              <li key={title} className="rounded-lg border border-border bg-panel2 px-3 py-2">
                <div className="text-[12.5px] font-semibold text-text">{title}</div>
                <div className="mt-0.5">{body}</div>
              </li>
            ))}
          </ol>
        </Panel>

        <div className="flex flex-col gap-4">
          <Panel title="Prompt optimiser: protected regions and rules" subtitle="Structural clean-up only — no model calls, no paraphrasing, no token rewriting.">
            <div className="mb-3 grid gap-2">
              {(Object.keys(MODE_DESCRIPTIONS) as (keyof typeof MODE_DESCRIPTIONS)[]).map((m) => (
                <div key={m} className="rounded-lg border border-border bg-panel2 px-3 py-2">
                  <div className="text-[12px] font-semibold text-text capitalize">{m}</div>
                  <div className="mt-0.5 text-[11.5px] leading-relaxed text-muted">{MODE_DESCRIPTIONS[m]}</div>
                </div>
              ))}
            </div>
            <ul className="list-disc space-y-1.5 pl-4 text-[12.5px] leading-relaxed text-muted">
              <li>Fenced code blocks, indented code, JSON-looking blocks, block quotes and Markdown tables are protected and copied verbatim.</li>
              <li>Duplicate paragraphs, lines and (when enabled) sentences are removed only for exact-normalised matches, subject to minimum length and safety guards.</li>
              <li>Any unit containing digits, numbers, URLs, email addresses, inline code, negation words or constraint keywords is never deduplicated or treated as boilerplate.</li>
              <li>Boilerplate removal is opt-in and restricted to a recognised phrase list plus up to 20 user phrases; guarded units are skipped.</li>
              <li>Structural preservation checks (protected blocks intact, URLs preserved, numbers preserved, inline code preserved, no empty output) are necessary conditions, not proof of meaning.</li>
              <li>If the optimised text is longer than the original, no saving is claimed (tokens saved clamped at zero) and the table still shows both counts.</li>
            </ul>
          </Panel>

          <Panel title="Financial model" subtitle="Simple linear estimates driven entirely by user-editable illustrative prices.">
            <div className="code-block text-text">
              <div>totalEstimatedCost = prepaidFixedCost + overflowTokens × (overflowPricePerMillion / 1,000,000)</div>
              <div className="mt-1.5">totalCostSavings(candidate) = cost(FCFS) − cost(candidate)</div>
              <div className="mt-1.5">relativeSavings = totalCostSavings ÷ cost(FCFS) &nbsp;→&nbsp; N/A if cost(FCFS) = 0</div>
              <div className="mt-1.5">promptInputSavings = max(0, originalTokens − optimisedTokens) × (inputPricePerMillion / 1,000,000)</div>
            </div>
            <ul className="mt-3 list-disc space-y-1.5 pl-4 text-[12.5px] leading-relaxed text-muted">
              <li>Fixed prepaid cost is identical for every algorithm and is never double-counted in savings.</li>
              <li>Unused prepaid capacity is treated as expired value, not as recoverable cash or a refund.</li>
              <li>Savings are avoided future overflow expenditure, not realised revenue. Negative savings are preserved everywhere.</li>
              <li>Prompt savings estimate input-token cost only; output tokens, retries, latency and cache effects are excluded.</li>
              <li>Prompt-layer and scheduling-layer savings are independent and are never summed into a single headline number.</li>
              <li>{PRICING_DISCLAIMER}</li>
            </ul>
          </Panel>
        </div>
      </div>

      <Panel className="mt-4" title="Scheduling model assumptions" subtitle="The model is intentionally simpler than real AI serving infrastructure so behaviour stays explainable and reproducible.">
        <div className="grid gap-x-8 gap-y-2 text-[12.5px] leading-relaxed text-muted md:grid-cols-2">
          <ul className="list-disc space-y-1.5 pl-4">
            <li>Time is discrete: a horizon of P buckets, each with a display length in hours. Capacity expires at the end of every bucket and never carries over.</li>
            <li>Prepaid capacity per bucket is a configured distribution of total capacity, minus fixed-utilisation reservation, after failure events.</li>
            <li>Tasks arrive in a bucket (0-based), have whole-token demand, priority 1–5, a deadline bucket, a flexibility flag and a category.</li>
            <li>Tasks may be preempted and split across buckets; scheduling is token-level, not whole-task atomic.</li>
            <li>A task attempt can consume any amount up to the bucket's remaining prepaid capacity even if it cannot finish that bucket; it continues next bucket.</li>
          </ul>
          <ul className="list-disc space-y-1.5 pl-4">
            <li>Prepaid tokens are always consumed before overflow within a bucket. Overflow is charged immediately at the overflow price.</li>
            <li>Policies decide the order tasks receive tokens and when overflow is permitted (typically only when a deadline is imminent or already due).</li>
            <li>An attempt that reaches 100% of its remaining tokens completes for the bucket; a deterministic failure roll is drawn then. A failed attempt discards progress and restarts from full token demand on retry.</li>
            <li>Retries use bounded exponential backoff: min(2^(k−1), 4) buckets after the k-th failed attempt, up to the retry limit. Failed attempts still consume tokens, counted as retry overhead.</li>
            <li>Optional simulated rejection after execution uses a separate retry budget and exponential delay of one to eight buckets. The JSON validation page checks real input against rules separately.</li>
            <li>Mean wait covers completed tasks through completion. The priority-weighted score also charges unserved tasks through the horizon. Lower spend may reflect fewer accepted or on-time tasks. Compare these counts before interpreting cost differences.</li>
            <li>Failure rolls use a stateless deterministic hash of seed, task id, attempt index and stream. Timing changes exposure to failure windows while the draw stays fixed.</li>
            <li>Each task ends as completed (on time or late), permanently failed (retries exhausted) or deferred (incomplete when the horizon ends).</li>
          </ul>
        </div>
        <p className="mt-3 rounded-lg border border-border bg-panel2 px-3 py-2 text-[11.5px] leading-relaxed text-muted">
          These are modelling choices, not claims about any provider's real rate limits, token accounting or failure behaviour. Simulated overflow is a modelling construct representing usage beyond prepaid capacity within a bucket.
        </p>
      </Panel>

      <Panel className="mt-4" title="Scheduling algorithms compared" subtitle="All heuristics are deterministic; none is guaranteed to find the global cost minimum.">
        <TableWrap>
          <table className="w-full min-w-[820px] border-collapse text-left">
            <thead>
              <tr>
                <th className="th">Algorithm</th>
                <th className="th">Ordering / policy</th>
                <th className="th">Stated complexity</th>
                <th className="th">Key assumption / limitation</th>
              </tr>
            </thead>
            <tbody>
              {ALGORITHMS.map((a) => (
                <tr key={a.id}>
                  <td className="td align-top">
                    <div className="font-medium">{a.label}</div>
                    <div className="mono mt-0.5 text-[10.5px] text-faint">{a.id}</div>
                  </td>
                  <td className="td align-top text-muted">{a.description}</td>
                  <td className="td align-top text-muted">{a.complexity}</td>
                  <td className="td align-top text-muted">{a.assumptions}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </TableWrap>
        <div className="mt-3 grid gap-3 lg:grid-cols-2">
          <Disclosure summary="Multi-objective function (normalisation, weights, lower is better)" defaultOpen>
            <div className="code-block text-text">
              <div>overflowCost = clamp(overflowCost ÷ (referenceTokens × overflowPricePerToken), 0, 5)</div>
              <div>referenceTokens = available prepaid tokens, or total demand if capacity is zero. Zero prices give zero cost penalty.</div>
              <div>deadlineViolations = deadlineViolatingTasks ÷ taskCount</div>
              <div>priorityDelay = clamp(meanPriorityWeightedDelay ÷ (periods × 2.4), 0, 1)</div>
              <div>unusedCapacity = unusedPrepaid ÷ totalAvailable</div>
              <div>completionGap = 1 − completionRate</div>
              <div>computationOverhead = (candidatesEvaluated − 1) ÷ (totalCandidates − 1)</div>
              <div className="mt-1.5">total = Σ weightᵢ × componentᵢ ÷ Σ weightᵢ</div>
            </div>
            <ul className="mt-2 list-disc space-y-1 pl-4 text-[12px]">
              <li>Weights are dimensionless user preferences clamped to [0, 100]. They affect candidate selection and early-overflow decisions, never measured metrics.</li>
              <li>The computation-overhead component is a deterministic effort proxy based on candidate count, not measured wall-clock time, so objective values stay reproducible.</li>
              <li>The multi-objective algorithm evaluates six deterministic parameter candidates (base plus variations) and keeps the lowest objective. This is bounded local search over a small candidate set — not global optimisation.</li>
              <li>The same objective total is reported for every algorithm so they are comparable, although multi-objective search chooses its candidate retrospectively from six full runs.</li>
            </ul>
          </Disclosure>
          <Disclosure summary="Savings, aggregation and N/A semantics" defaultOpen>
            <ul className="list-disc space-y-1 pl-4 text-[12px]">
              <li>For each seed, every algorithm shares the identical task list, bucket capacities, events, weights and (for generated workloads) seed. Savings vs FCFS are computed per seed, then averaged.</li>
              <li>Each seed regenerates the synthetic workload and failure rolls. Imported custom tasks stay fixed across seeds; only failure rolls vary.</li>
              <li>Mean and median use finite values; sample standard deviation uses n−1 and is unavailable for a single seed. Min/max are over finite values. Metrics with no finite value render as N/A.</li>
              <li>Undefined ratios (relative savings when FCFS cost = 0; WAPE when actual holdout demand sums to zero; mean waiting time with no tasks; failure recovery rate when no task failed; token reduction with empty prompt) are reported as N/A, never coerced to zero.</li>
              <li>Saved-experiment comparisons are descriptive only; controlled algorithm comparisons require identical scenarios across seeds.</li>
            </ul>
          </Disclosure>
        </div>
      </Panel>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel title="Exact reference solver vs preemptive simulator" subtitle="Two different models — do not confuse one for a proof about the other.">
          <div className="grid gap-2 sm:grid-cols-2">
            {[
              ['Exact atomic reference', ['Non-preemptive: each task assigned whole to one bucket.', 'No splitting, retries, failures or failure events.', 'Cost = overflowTokens × price + unassignedTasks × violationPenalty.', 'Exhaustive enumeration with branch-and-bound; globally optimal for this model.', 'Feasible for ≤ 8 tasks and ≤ 6 buckets.']],
              ['Main simulator', ['Preemptive token-level allocation across buckets.', 'Retries, deterministic per-attempt failures and events.', 'Objective is normalised weighted sum; cost is overflow + fixed prepaid.', 'Heuristics only; optimality gap unknown.', 'Handles up to 10,000 tasks and 48 buckets in the worker.']],
            ].map(([title, items]) => (
              <div key={title as string} className="rounded-lg border border-border bg-panel2 px-3 py-2.5">
                <div className="text-[12.5px] font-semibold text-text">{title as string}</div>
                <ul className="mt-1 list-disc space-y-1 pl-4 text-[11.5px] leading-relaxed text-muted">
                  {(items as string[]).map((it) => (
                    <li key={it}>{it}</li>
                  ))}
                </ul>
              </div>
            ))}
          </div>
          <p className="mt-3 text-[12px] leading-relaxed text-muted">
            The exact panel on the Benchmarks page exists to demonstrate honestly that greedy heuristics can be suboptimal. A zero gap on one small instance is not evidence of general optimality, and a positive gap on the atomic model does not directly quantify the preemptive simulator's gap.
          </p>
        </Panel>

        <Panel title="Forecasting baselines" subtitle="Transparent statistics evaluated on a chronological holdout; no training, no future leakage.">
          <div className="flex flex-col gap-2">
            {FORECAST_METHODS.map((m) => (
              <div key={m.id} className="rounded-lg border border-border bg-panel2 px-3 py-2">
                <div className="flex items-center gap-2">
                  <LineChart size={13} className="text-accentstrong" />
                  <span className="text-[12.5px] font-medium text-text">{m.label}</span>
                  <span className="mono text-[10.5px] text-faint">{m.id}</span>
                </div>
                <p className="mt-0.5 text-[11.5px] leading-relaxed text-muted">{m.description}</p>
              </div>
            ))}
          </div>
          <ul className="mt-3 list-disc space-y-1.5 pl-4 text-[12px] leading-relaxed text-muted">
            <li>The final <span className="mono">holdoutFraction</span> of observations is held out chronologically (10–50%). Each holdout point is predicted one step ahead using only observations that precede it; no shuffling.</li>
            <li>Forecast horizon predictions are produced recursively from the historical series only; availability depends on enough history for the chosen method (e.g. W observations for moving average, 2 full seasons for seasonal baseline).</li>
            <li>Metrics: MAE = mean |error|; RMSE = √mean(error²); WAPE = Σ|error| ÷ Σ actual demand (N/A if the denominator is zero).</li>
            <li>Synthetic demand histories are deterministic trend + sinusoidal seasonality + seeded uniform noise — clearly labelled simulated, not provider telemetry. Imported CSV/JSON stays in the tab.</li>
            <li>Forecast-vs-capacity overload and unused capacity are planning signals computed against an editable planned capacity; they are not provider throttling predictions.</li>
          </ul>
        </Panel>
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel title="Limitations" subtitle="Read these before quoting any number from the tool.">
          <ul className="list-disc space-y-1.5 pl-4 text-[12.5px] leading-relaxed text-muted">
            {REPORT_LIMITATIONS.map((l) => (
              <li key={l}>{l}</li>
            ))}
            <li>No part of the app calls a paid API, sends prompt text over the network, or uses a backend/database/analytics.</li>
            <li>Display tables on some pages show the first N rows for responsiveness; underlying computations always use the full arrays.</li>
          </ul>
        </Panel>
        <Panel title="Reproducibility, exports and security notes" subtitle="Determinism and safe exports are treated as product features.">
          <ul className="list-disc space-y-1.5 pl-4 text-[12.5px] leading-relaxed text-muted">
            <li>All randomness comes from seeded PRNGs (Mulberry32) and stateless hashes. Given the same configuration, seeds, task source and app version, results reproduce exactly; only measured compute time varies.</li>
            <li>Benchmark and single-run simulations execute in a Web Worker; cancellation stops between algorithm runs and partial results are clearly labelled.</li>
            <li>CSV exports preserve numeric signs and prefix text cells that start with <span className="mono">= + - @</span> (plus tab/CR) after leading whitespace with an apostrophe, preventing spreadsheet formula injection.</li>
            <li>Imported scenario JSON and task/history files are parsed as data only (never evaluated), size-limited and validated; rejected imports change nothing.</li>
            <li>Prompt text, imported task contents and history series are never written to localStorage or included in exports/reports. Only token counts are persisted.</li>
            <li>Saved experiments retain configuration and benchmark metrics; the cache key is versioned (<span className="mono">tokenflux:v2</span>); legacy <span className="mono">velora-tokenlab:v1</span> data is validated and migrated once, with the legacy key kept for rollback.</li>
          </ul>
        </Panel>
      </div>

      <div className="mt-4 flex items-center gap-2 text-[11.5px] text-faint">
        <ShieldCheck size={13} />
        <BookOpen size={13} />
        <span>
          TokenFlux {APP_VERSION} — research prototype by {AUTHOR}. See the reviewer README for scope and credits.
        </span>
      </div>
    </div>
  );
}
