import { APP_VERSION, ENGINE_VERSION } from './version';
import { ALGORITHMS, DEFAULT_OBJECTIVE_WEIGHTS, sanitizeWeights, type FailureEvent, type ObjectiveWeights } from './scheduler/model';
import { AGGREGATED_METRICS, type AlgorithmBenchmark, type BenchmarkOutput, type MetricKey } from './benchmark';
import {
  DEFAULT_WORKLOAD_CONFIG,
  sanitizeConfig,
  type WorkloadConfig,
} from './workload';
import { DEFAULT_PRICING, formatMoney, formatPercent, formatSignedPercent, formatTokens, PRICING_DISCLAIMER, sanitizeCurrency, type PricingConfig } from './finance';
import { describeConfig } from './scenarios';

// ---------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------

/**
 * Convert any value into a safe CSV cell.
 * Numbers stay numeric. Strings that start with a spreadsheet formula trigger
 * (= + - @ tab CR, after optional leading whitespace) are prefixed with an apostrophe.
 */
export function safeCsvCell(value: unknown): string {
  if (value === null || value === undefined) return '';
  if (typeof value === 'number') return Number.isFinite(value) ? String(value) : 'N/A';
  if (typeof value === 'boolean') return value ? 'true' : 'false';
  let s = String(value);
  s = s.split(String.fromCharCode(0)).join('');
  const firstNonSpace = s.replace(/^\s+/, '').charAt(0);
  if (firstNonSpace === '=' || firstNonSpace === '+' || firstNonSpace === '-' || firstNonSpace === '@' || s.startsWith('\t') || s.startsWith('\r') || s.startsWith('\n')) {
    s = `'${s}`;
  }
  return s;
}

function csvCell(value: unknown): string {
  if (typeof value === 'number') return Number.isFinite(value) ? String(value) : 'N/A';
  if (typeof value === 'boolean') return value ? 'true' : 'false';
  if (value === null || value === undefined) return '';
  const s = safeCsvCell(value);
  return `"${s.replace(/"/g, '""')}"`;
}

export function toCsv(headers: string[], rows: unknown[][]): string {
  const lines = [headers.map(csvCell).join(',')];
  for (const row of rows) lines.push(row.map(csvCell).join(','));
  return `${lines.join('\r\n')}\r\n`;
}

const PER_SEED_COLUMNS = [
  'seed',
  'algorithm',
  'label',
  'taskCount',
  'totalDemandTokens',
  'consumedTokens',
  'prepaidUsed',
  'overflowTokens',
  'unusedPrepaid',
  'capacityUtilization',
  'completionRate',
  'deadlineCompliance',
  'deadlineViolations',
  'meanWaitingBuckets',
  'meanWaitingHours',
  'retryTokens',
  'retryOverheadRatio',
  'totalFailures',
  'recoveredTasks',
  'permanentlyFailedTasks',
  'deferredTasks',
  'failureRecoveryRate',
  'overflowCost',
  'totalEstimatedCost',
  'avoidedOverflowExpenditure',
  'totalCostSavings',
  'relativeSavings',
  'utilizationImprovementPp',
  'computeTimeMs',
  'objectiveTotal',
  'validationMode',
  'validationFailureRate',
  'validationRejectionEvents',
  'executionCompletedTasks',
  'validatedOutputs',
  'rejectedOutputs',
  'firstAttemptAccepted',
  'firstAttemptAcceptanceRate',
  'finalAcceptanceRate',
  'deadlineAdjustedAcceptedRate',
  'retryExpenditure',
  'repeatAttemptExpenditure',
  'rejectedOutputExpenditure',
  'usefulValidatedTokens',
  'costPerCompletedTask',
  'costPerValidatedOutput',
  'completedTasks',
  'onTimeCompleted',
  'comparableService',
  'engineVersion',
] as const;

export function benchmarkPerSeedCsv(benchmark: BenchmarkOutput): string {
  const rows: unknown[][] = [];
  for (const alg of benchmark.algorithms) {
    for (const run of alg.perSeed) {
      const m = run.metrics;
      rows.push([
        run.seed,
        alg.algorithm,
        alg.label,
        m.taskCount,
        m.totalDemandTokens,
        m.consumedTokens,
        m.prepaidUsed,
        m.overflowTokens,
        m.unusedPrepaid,
        m.capacityUtilization,
        m.completionRate,
        m.deadlineCompliance,
        m.deadlineViolations,
        m.meanWaitingBuckets ?? 'N/A',
        m.meanWaitingHours ?? 'N/A',
        m.retryTokens,
        m.retryOverheadRatio,
        m.totalFailures,
        m.recoveredTasks,
        m.permanentlyFailedTasks,
        m.deferredTasks,
        m.failureRecoveryRate ?? 'N/A',
        m.overflowCost,
        m.totalEstimatedCost,
        run.avoidedOverflowExpenditure,
        run.totalCostSavings,
        run.relativeSavings ?? 'N/A',
        run.utilizationImprovementPp,
        m.computeTimeMs,
        run.objectiveTotal,
        m.validationMode ? 1 : 0,
        m.validationFailureRate ?? 0,
        m.validationRejectionEvents ?? 0,
        m.executionCompletedTasks ?? 'N/A',
        m.validatedOutputs ?? 'N/A',
        m.rejectedOutputs ?? 'N/A',
        m.firstAttemptAccepted ?? 'N/A',
        m.firstAttemptAcceptanceRate ?? 'N/A',
        m.finalAcceptanceRate ?? 'N/A',
        m.deadlineAdjustedAcceptedRate ?? 'N/A',
        m.retryExpenditure ?? 'N/A',
        m.repeatAttemptExpenditure ?? 'N/A',
        m.rejectedOutputExpenditure ?? 'N/A',
        m.usefulValidatedTokens ?? 'N/A',
        m.costPerCompletedTask ?? 'N/A',
        m.costPerValidatedOutput ?? 'N/A',
        m.completedTasks,
        m.onTimeCompleted,
        run.comparableService ?? 'N/A',
        benchmark.engineVersion ?? 'unknown',
      ]);
    }
  }
  return toCsv([...PER_SEED_COLUMNS], rows);
}

export function benchmarkSummaryCsv(benchmark: BenchmarkOutput): string {
  const headers = [
    'algorithm',
    'label',
    'seeds',
    'meanAvoidedOverflow',
    'meanTotalCostSavings',
    'meanRelativeSavings',
    'meanUtilizationImprovementPp',
    'meanObjectiveTotal',
    'meanComputeTimeMs',
    'pairedSeeds',
    'costSavings_std',
    'costSavings_ci95Lower',
    'costSavings_ci95Upper',
    'costSavings_wins',
    'costSavings_losses',
    'costSavings_ties',
    'overflowTokensSaved_ci95Lower',
    'overflowTokensSaved_ci95Upper',
    'costSavings_median', 'costSavings_min', 'costSavings_max',
    'completedDelta_mean', 'onTimeDelta_mean', 'matchedPairs', 'matchedSavings_mean',
    'matchedSavings_ci95Lower', 'matchedSavings_ci95Upper',
  ];
  for (const key of AGGREGATED_METRICS) {
    headers.push(`${key}_mean`, `${key}_median`, `${key}_std`, `${key}_min`, `${key}_max`);
  }
  const rows: unknown[][] = benchmark.algorithms.map((a) => {
    const row: unknown[] = [
      a.algorithm,
      a.label,
      a.perSeed.length,
      a.meanAvoidedOverflow,
      a.meanTotalCostSavings,
      a.meanRelativeSavings ?? 'N/A',
      a.meanUtilizationImprovementPp,
      a.meanObjectiveTotal,
      a.meanComputeTimeMs,
      a.pairedStatistics?.pairs ?? 'N/A',
      a.pairedStatistics?.costSavings?.std ?? 'N/A',
      a.pairedStatistics?.costSavings?.ci95Lower ?? 'N/A',
      a.pairedStatistics?.costSavings?.ci95Upper ?? 'N/A',
      a.pairedStatistics?.costSavings?.positives ?? 'N/A',
      a.pairedStatistics?.costSavings?.negatives ?? 'N/A',
      a.pairedStatistics?.costSavings?.ties ?? 'N/A',
      a.pairedStatistics?.overflowTokensSaved?.ci95Lower ?? 'N/A',
      a.pairedStatistics?.overflowTokensSaved?.ci95Upper ?? 'N/A',
      a.pairedStatistics?.costSavings?.median ?? 'N/A',
      a.pairedStatistics?.costSavings?.min ?? 'N/A',
      a.pairedStatistics?.costSavings?.max ?? 'N/A',
      a.pairedStatistics?.completedDelta?.mean ?? 'N/A',
      a.pairedStatistics?.onTimeDelta?.mean ?? 'N/A',
      a.pairedStatistics?.comparableSavings?.n ?? 0,
      a.pairedStatistics?.comparableSavings?.mean ?? 'N/A',
      a.pairedStatistics?.comparableSavings?.ci95Lower ?? 'N/A',
      a.pairedStatistics?.comparableSavings?.ci95Upper ?? 'N/A',
    ];
    for (const key of AGGREGATED_METRICS) {
      const agg = a.aggregates[key as MetricKey];
      if (!agg) row.push('N/A', 'N/A', 'N/A', 'N/A', 'N/A');
      else row.push(agg.mean, agg.median, agg.std ?? 'N/A', agg.min, agg.max);
    }
    return row;
  });
  return toCsv(headers, rows);
}

// ---------------------------------------------------------------------------
// Scenario (de)serialisation
// ---------------------------------------------------------------------------

export interface PortableScenario {
  name: string;
  workload: WorkloadConfig;
  events: FailureEvent[];
  weights: ObjectiveWeights;
  pricing?: PricingConfig;
}

export function scenarioToJson(scenario: PortableScenario): string {
  return JSON.stringify(
    {
      kind: 'tokenflux-scenario',
      version: 2,
      app: 'TokenFlux',
      appVersion: APP_VERSION,
      exportedAt: new Date().toISOString(),
      name: scenario.name,
      workload: scenario.workload,
      events: scenario.events,
      weights: scenario.weights,
      pricing: scenario.pricing ?? null,
    },
    null,
    2,
  );
}

export interface ScenarioParseResult {
  ok: boolean;
  errors: string[];
  scenario?: PortableScenario;
}

const DISTRIBUTIONS = ['uniform', 'front-loaded', 'back-loaded', 'peak-weighted'];
const ARRIVAL_PROFILES = ['uniform', 'front-loaded', 'back-loaded', 'mid-peak'];
const EVENT_TYPES = ['capacity-reduction', 'demand-spike', 'temporary-failure', 'resource-exhaustion'];

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

function num(v: unknown): number | null {
  if (typeof v === 'number' && Number.isFinite(v)) return v;
  if (typeof v === 'string' && v.trim() !== '' && Number.isFinite(Number(v))) return Number(v);
  return null;
}

/** Validate and import an exported scenario JSON. Never evaluates imported strings. */
export function parseScenarioJson(text: string): ScenarioParseResult {
  if (text.length > 500_000) return { ok: false, errors: ['Scenario file exceeds the 500 KB limit.'] };
  if (text.trim() === '') return { ok: false, errors: ['Scenario file is empty.'] };
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch (err) {
    return { ok: false, errors: [`Invalid JSON: ${err instanceof Error ? err.message : String(err)}`] };
  }
  if (!isRecord(parsed)) return { ok: false, errors: ['Scenario JSON must be an object.'] };
  const root = isRecord(parsed.scenario) ? parsed.scenario : parsed;
  const errors: string[] = [];

  const nameRaw = typeof root.name === 'string' ? root.name.trim() : '';
  const name = (nameRaw || 'Imported scenario').slice(0, 120);

  if (!isRecord(root.workload)) {
    return { ok: false, errors: ['Scenario is missing a "workload" configuration object.'] };
  }
  const w = root.workload;
  const requiredNumbers = ['seed', 'taskCount', 'periods', 'totalCapacity', 'fixedUtilisation', 'flexRatio', 'urgentRatio', 'failureRate', 'retryLimit', 'overflowPricePerMillion'];
  for (const key of requiredNumbers) {
    if (num(w[key]) === null) errors.push(`workload.${key} must be a finite number.`);
  }
  if (typeof w.capacityDistribution !== 'string' || !DISTRIBUTIONS.includes(w.capacityDistribution)) {
    errors.push(`workload.capacityDistribution must be one of: ${DISTRIBUTIONS.join(', ')}.`);
  }
  if (w.arrivalProfile !== undefined && (typeof w.arrivalProfile !== 'string' || !ARRIVAL_PROFILES.includes(w.arrivalProfile))) {
    errors.push(`workload.arrivalProfile must be one of: ${ARRIVAL_PROFILES.join(', ')}.`);
  }
  const taskCount = num(w.taskCount);
  const periods = num(w.periods);
  const totalCapacity = num(w.totalCapacity);
  if (taskCount !== null && (!Number.isInteger(taskCount) || taskCount < 0 || taskCount > 20_000)) errors.push('workload.taskCount must be an integer from 0 to 20,000.');
  if (periods !== null && (!Number.isInteger(periods) || periods < 1 || periods > 48)) errors.push('workload.periods must be an integer from 1 to 48.');
  if (totalCapacity !== null && (totalCapacity < 0 || totalCapacity > 1e12)) errors.push('workload.totalCapacity must be between 0 and 1,000,000,000,000.');
  if (errors.length > 0) return { ok: false, errors };

  const merged = { ...DEFAULT_WORKLOAD_CONFIG };
  for (const [key, defaultValue] of Object.entries(DEFAULT_WORKLOAD_CONFIG)) {
    if (typeof defaultValue !== 'number' || w[key] === undefined) continue;
    const value = num(w[key]);
    if (value === null || Math.abs(value) > 1e12) errors.push(`Invalid numeric workload.${key}.`);
    else Object.assign(merged, { [key]: value });
  }
  if (errors.length) return { ok: false, errors };
  const workload = sanitizeConfig({
    ...merged,
    seed: num(w.seed) ?? DEFAULT_WORKLOAD_CONFIG.seed,
    taskCount: taskCount ?? 0,
    periods: periods ?? 12,
    totalCapacity: totalCapacity ?? 0,
    capacityDistribution: w.capacityDistribution as WorkloadConfig['capacityDistribution'],
    arrivalProfile: (typeof w.arrivalProfile === 'string' ? w.arrivalProfile : 'mid-peak') as WorkloadConfig['arrivalProfile'],
    peakPeriods: Array.isArray(w.peakPeriods) ? w.peakPeriods.map((p) => num(p)).filter((p): p is number => p !== null) : [],
    currency: typeof w.currency === 'string' ? sanitizeCurrency(w.currency) : 'USD',
  });

  const events: FailureEvent[] = [];
  if (root.events !== undefined) {
    if (!Array.isArray(root.events)) errors.push('"events" must be an array.');
    else if (root.events.length > 200) errors.push('"events" may contain at most 200 entries.');
    else {
      root.events.forEach((ev, i) => {
        if (!isRecord(ev)) {
          errors.push(`events[${i}] must be an object.`);
          return;
        }
        if (typeof ev.type !== 'string' || !EVENT_TYPES.includes(ev.type)) {
          errors.push(`events[${i}].type must be one of: ${EVENT_TYPES.join(', ')}.`);
          return;
        }
        const start = num(ev.startPeriod);
        const end = num(ev.endPeriod ?? ev.startPeriod);
        const mag = num(ev.magnitude ?? 0);
        if (start === null || end === null || mag === null) {
          errors.push(`events[${i}] needs numeric startPeriod, endPeriod and magnitude.`);
          return;
        }
        events.push({
          id: typeof ev.id === 'string' && ev.id ? ev.id.slice(0, 40) : `event-${i + 1}`,
          type: ev.type as FailureEvent['type'],
          startPeriod: Math.max(0, Math.round(start)),
          endPeriod: Math.max(0, Math.round(end)),
          magnitude: mag,
          label: typeof ev.label === 'string' ? ev.label.slice(0, 80) : undefined,
        });
      });
    }
  }

  let weights: ObjectiveWeights = { ...DEFAULT_OBJECTIVE_WEIGHTS };
  if (root.weights !== undefined) {
    if (!isRecord(root.weights)) errors.push('"weights" must be an object.');
    else {
      const wObj = root.weights;
      for (const k of Object.keys(DEFAULT_OBJECTIVE_WEIGHTS) as (keyof ObjectiveWeights)[]) {
        if (wObj[k] !== undefined && (num(wObj[k]) === null || (num(wObj[k]) as number) < 0 || (num(wObj[k]) as number) > 100)) {
          errors.push(`weights.${k} must be a number between 0 and 100.`);
        }
      }
      weights = sanitizeWeights(wObj as Partial<ObjectiveWeights>);
    }
  }

  let pricing: PricingConfig | undefined;
  if (root.pricing !== undefined && root.pricing !== null) {
    if (!isRecord(root.pricing)) errors.push('"pricing" must be an object or null.');
    else {
      const p = root.pricing;
      const input = num(p.inputPricePerMillion);
      const output = num(p.outputPricePerMillion);
      const overflow = num(p.overflowPricePerMillion);
      const fixed = num(p.prepaidFixedCost);
      if (input === null || output === null || overflow === null || fixed === null) errors.push('pricing fields must be numeric.');
      else if ([input, output, overflow, fixed].some((v) => v < 0 || v > 1e6)) errors.push('pricing fields must be between 0 and 1,000,000.');
      else pricing = { currency: typeof p.currency === 'string' ? sanitizeCurrency(p.currency) : 'USD', inputPricePerMillion: input, outputPricePerMillion: output, overflowPricePerMillion: overflow, prepaidFixedCost: fixed };
    }
  }

  if (errors.length > 0) return { ok: false, errors };
  return { ok: true, errors: [], scenario: { name, workload, events, weights, pricing } };
}

// ---------------------------------------------------------------------------
// Experiment report
// ---------------------------------------------------------------------------

export interface PromptStats {
  encoding: string;
  originalTokens: number;
  optimisedTokens: number;
  tokensSaved: number;
  reductionFraction: number | null;
  mode: string;
}

export interface ExperimentReportInput {
  experimentName: string;
  workload: WorkloadConfig;
  events: FailureEvent[];
  weights: ObjectiveWeights;
  seeds: number[];
  taskSource: 'generated' | 'imported';
  taskCount: number;
  benchmark: BenchmarkOutput | null;
  promptStats?: PromptStats | null;
  pricing?: PricingConfig | null;
}

interface ExportedAlgorithm {
  algorithm: string;
  label: string;
  meanAvoidedOverflow: number;
  meanTotalCostSavings: number;
  meanRelativeSavings: number | null;
  meanUtilizationImprovementPp: number;
  meanObjectiveTotal: number;
  meanComputeTimeMs: number;
  aggregates: AlgorithmBenchmark['aggregates'];
  pairedStatistics?: AlgorithmBenchmark['pairedStatistics'];
  perSeedMetrics: { seed: number; comparableService?: boolean; metrics: Record<string, unknown>; objectiveTotal: number }[];
}

export interface ExperimentReport {
  kind: 'tokenflux-experiment-report';
  app: string;
  version: string;
  engineVersion: string;
  generatedAt: string;
  experimentName: string;
  configuration: {
    workload: WorkloadConfig;
    events: FailureEvent[];
    objectiveWeights: ObjectiveWeights;
    seeds: number[];
    taskSource: string;
    taskCount: number;
  };
  inputAssumptions: {
    pricing: PricingConfig;
    pricingNote: string;
    objectiveWeightsNote: string;
  };
  promptStatistics: PromptStats | null;
  results: {
    baselineAlgorithm: string;
    algorithms: ExportedAlgorithm[];
    scenarioStats: BenchmarkOutput['scenarioStats'] | null;
  } | null;
  limitations: string[];
  methodology: string[];
}

export const REPORT_LIMITATIONS: string[] = [
  'Savings columns are signed simulated spend differences. Compare completion and deadlines per seed. Lower expenditure can reflect less work delivered.',
  'Workloads, failures and capacity events are deterministic simulations, not live AI infrastructure.',
  'Algorithm execution time is measured in this browser on this device and varies with hardware and load.',
  'Financial figures use illustrative user-editable prices and are estimates, not invoices or provider quotes.',
  'Unused prepaid capacity is treated as expired value, not recoverable cash.',
  'Prompt optimisation performs structural text transformations only; semantic equivalence is not established.',
  'Heuristics (including the multi-objective local search) are not guaranteed to find the global optimum.',
  'The exact reference solver applies only to a simplified non-preemptive atomic model on small instances.',
  'Statistical forecasts are simple baselines (moving average, exponential smoothing, seasonal decomposition), not trained neural networks.',
];

export const REPORT_METHODOLOGY: string[] = [
  'The seeded generator (Mulberry32) creates tasks with arrival time, token demand, priority, deadline, flexibility, category and failure probability.',
  'Prepaid capacity is divided across time buckets and expires at each bucket boundary. Fixed utilisation is reserved before scheduling; overflow tokens are charged at the overflow price.',
  'All six algorithms receive the same scenario (tasks, buckets, events, weights). Tasks may be split across buckets; each attempt consumes tokens once and failed attempts consume their tokens again on retry.',
  'Per-attempt failure rolls use a stateless deterministic hash of seed, task id, attempt index and stream, so results are reproducible independent of task iteration order.',
  'Savings are computed against the FCFS baseline for the same seed. Negative savings mean the algorithm spent more on overflow than the baseline.',
  'The multi-objective comparator performs retrospective bounded local search over six deterministic parameter candidates using a normalised weighted objective.',
  'CSV exports protect against spreadsheet formula injection by prefixing risky text cells with an apostrophe.',
];

export function buildExperimentReport(input: ExperimentReportInput): ExperimentReport {
  let algorithms: ExportedAlgorithm[] | null = null;
  if (input.benchmark) {
    algorithms = input.benchmark.algorithms.map((a) => ({
      algorithm: a.algorithm,
      label: a.label,
      meanAvoidedOverflow: a.meanAvoidedOverflow,
      meanTotalCostSavings: a.meanTotalCostSavings,
      meanRelativeSavings: a.meanRelativeSavings,
      meanUtilizationImprovementPp: a.meanUtilizationImprovementPp,
      meanObjectiveTotal: a.meanObjectiveTotal,
      meanComputeTimeMs: a.meanComputeTimeMs,
      aggregates: a.aggregates,
      pairedStatistics: a.pairedStatistics,
      perSeedMetrics: a.perSeed.map((r) => ({ seed: r.seed, comparableService: r.comparableService, metrics: { ...r.metrics }, objectiveTotal: r.objectiveTotal })),
    }));
  }
  const pricing = input.pricing ?? {
    ...DEFAULT_PRICING,
    currency: input.workload.currency,
    overflowPricePerMillion: input.workload.overflowPricePerMillion,
    prepaidFixedCost: input.workload.prepaidFixedCost,
  };
  return {
    kind: 'tokenflux-experiment-report',
    app: 'TokenFlux',
    version: APP_VERSION,
    engineVersion: input.benchmark ? input.benchmark.engineVersion ?? 'unknown' : ENGINE_VERSION,
    generatedAt: new Date().toISOString(),
    experimentName: input.experimentName,
    configuration: {
      workload: input.workload,
      events: input.events,
      objectiveWeights: input.weights,
      seeds: input.benchmark?.algorithms[0]?.perSeed.map((r) => r.seed) ?? input.seeds,
      taskSource: input.taskSource,
      taskCount: input.taskCount,
    },
    inputAssumptions: {
      pricing,
      pricingNote: PRICING_DISCLAIMER,
      objectiveWeightsNote: 'Objective weights are user-editable dimensionless preferences used by the multi-objective ordering and local search.',
    },
    promptStatistics: input.promptStats ?? null,
    results: input.benchmark
      ? { baselineAlgorithm: input.benchmark.baselineAlgorithm, algorithms: algorithms ?? [], scenarioStats: input.benchmark.scenarioStats }
      : null,
    limitations: input.benchmark?.cancelled
      ? ['Partial benchmark. Only complete seed blocks are included.', ...REPORT_LIMITATIONS]
      : REPORT_LIMITATIONS,
    methodology: REPORT_METHODOLOGY,
  };
}

export function experimentReportToJson(report: ExperimentReport): string {
  return JSON.stringify(report, null, 2);
}

export function experimentReportToText(report: ExperimentReport): string {
  const lines: string[] = [];
  const w = report.configuration.workload;
  lines.push(`TokenFlux ${report.version} — Research experiment summary (${report.engineVersion})`);
  lines.push(`Generated: ${report.generatedAt}`);
  lines.push(`Experiment: ${report.experimentName}`);
  lines.push(
    `Configuration: ${describeConfig({ name: report.experimentName, workload: w, events: report.configuration.events, weights: report.configuration.objectiveWeights })}`,
  );
  lines.push(`Random seed(s): ${report.configuration.seeds.join(', ')}`);
  lines.push(`Task source: ${report.configuration.taskSource} · ${report.configuration.taskCount} tasks`);
  lines.push(`Failure events: ${report.configuration.events.length === 0 ? 'none' : report.configuration.events.map((e) => `${e.type} [${e.startPeriod}-${e.endPeriod}] ×${e.magnitude}`).join('; ')}`);
  lines.push('');
  if (report.results) {
    lines.push(`Algorithms (mean across ${report.configuration.seeds.length} seed(s); baseline = FCFS):`);
    for (const a of report.results.algorithms) {
      lines.push(
        `- ${a.label} (${a.algorithm}): total cost ${formatMoney(a.aggregates.totalEstimatedCost?.mean ?? null, w.currency)}, overflow tokens ${formatTokens(a.aggregates.overflowTokens?.mean ?? null)}, completion ${formatPercent(a.aggregates.completionRate?.mean ?? null)}, deadline compliance ${formatPercent(a.aggregates.deadlineCompliance?.mean ?? null)}, avoided overflow ${formatMoney(a.meanAvoidedOverflow, w.currency)}, savings vs baseline ${formatMoney(a.meanTotalCostSavings, w.currency)} (${formatSignedPercent(a.meanRelativeSavings)}), matched service on ${a.pairedStatistics?.comparableSavings?.n ?? 0} seeds, objective ${a.meanObjectiveTotal.toFixed(4)}, mean compute ${a.meanComputeTimeMs.toFixed(2)} ms`,
      );
    }
  } else {
    lines.push('No benchmark has been run for this experiment yet.');
  }
  if (report.promptStatistics) {
    const p = report.promptStatistics;
    lines.push('');
    lines.push(
      `Prompt statistics (${p.encoding}, ${p.mode}): ${p.originalTokens} → ${p.optimisedTokens} tokens, saved ${p.tokensSaved} (${formatPercent(p.reductionFraction)}). Prompt text is not included in exports.`,
    );
  }
  lines.push('');
  lines.push('Pricing assumptions: ' + report.inputAssumptions.pricingNote);
  lines.push('');
  lines.push('Limitations:');
  for (const l of report.limitations) lines.push(`- ${l}`);
  lines.push('');
  lines.push('Methodology:');
  for (const m of report.methodology) lines.push(`- ${m}`);
  lines.push('');
  lines.push('Developed by Pratham Patil · AI-assisted prototype');
  return lines.join('\n');
}

export function sanitizeFilename(name: string, fallback = 'tokenflux-export'): string {
  const cleaned = name
    .trim()
    .replace(/[^A-Za-z0-9._-]+/g, '-')
    .replace(/-+/g, '-')
    .replace(/^[-.]+|[-.]+$/g, '')
    .slice(0, 60);
  return cleaned || fallback;
}

export const ALGORITHM_IDS = ALGORITHMS.map((a) => a.id);
