import { matchedService } from './finance';
import { ENGINE_VERSION } from './version';
import { roundTo } from './rng';
import { generateWorkload, generateCapacity, sanitizeConfig, type Task, type WorkloadConfig } from './workload';
import {
  ALGORITHMS,
  DEFAULT_OBJECTIVE_WEIGHTS,
  prepareScenario,
  sanitizeWeights,
  type AlgorithmId,
  type AlgorithmResult,
  type BucketResult,
  type FailureEvent,
  type Metrics,
  type ObjectiveWeights,
  type Scenario,
} from './scheduler/model';
import { runAlgorithm } from './scheduler/algorithms';

export const MAX_SEEDS = 100;
export const SEED_COUNTS = [5, 10, 30, 50, 100] as const;

// Separate fixed blocks. Keep the second block untouched until evaluation.
export function seedBlock(count: typeof SEED_COUNTS[number], holdout = false): number[] {
  return Array.from({ length: count }, (_, i) => (holdout ? 1730294101 : 20260417) + i);
}

export type MetricKey = keyof Pick<
  Metrics,
  | 'totalDemandTokens'
  | 'consumedTokens'
  | 'prepaidUsed'
  | 'overflowTokens'
  | 'unusedPrepaid'
  | 'overflowCost'
  | 'totalEstimatedCost'
  | 'capacityUtilization'
  | 'completionRate'
  | 'deadlineCompliance'
  | 'deadlineViolations'
  | 'meanWaitingBuckets'
  | 'meanWaitingHours'
  | 'meanPriorityWeightedDelay'
  | 'retryTokens'
  | 'retryOverheadRatio'
  | 'totalFailures'
  | 'permanentlyFailedTasks'
  | 'deferredTasks'
  | 'failureRecoveryRate'
  | 'failureAdditionalOverflowCost'
  | 'computeTimeMs'
  | 'validationFailureRate'
  | 'validationRejectionEvents'
  | 'executionCompletedTasks'
  | 'validatedOutputs'
  | 'rejectedOutputs'
  | 'firstAttemptAccepted'
  | 'firstAttemptAcceptanceRate'
  | 'finalAcceptanceRate'
  | 'deadlineAdjustedAcceptedRate'
  | 'retryExpenditure'
  | 'repeatAttemptExpenditure'
  | 'rejectedOutputExpenditure'
  | 'usefulValidatedTokens'
  | 'costPerCompletedTask'
  | 'costPerValidatedOutput'
>;

export const AGGREGATED_METRICS: MetricKey[] = [
  'totalDemandTokens',
  'consumedTokens',
  'prepaidUsed',
  'overflowTokens',
  'unusedPrepaid',
  'overflowCost',
  'totalEstimatedCost',
  'capacityUtilization',
  'completionRate',
  'deadlineCompliance',
  'deadlineViolations',
  'meanWaitingBuckets',
  'meanWaitingHours',
  'meanPriorityWeightedDelay',
  'retryTokens',
  'retryOverheadRatio',
  'totalFailures',
  'permanentlyFailedTasks',
  'deferredTasks',
  'failureRecoveryRate',
  'failureAdditionalOverflowCost',
  'computeTimeMs',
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
];

export interface MetricAggregate {
  mean: number;
  median: number;
  std: number | null;
  min: number;
  max: number;
  count: number;
}

export function aggregate(values: number[]): MetricAggregate | null {
  const nums = values.filter((v) => Number.isFinite(v));
  if (nums.length === 0) return null;
  const sorted = [...nums].sort((a, b) => a - b);
  const n = sorted.length;
  const mean = sorted[0] === sorted[n - 1] ? sorted[0]! : nums.reduce((a, b) => a + b, 0) / n;
  const median = n % 2 === 1 ? (sorted[(n - 1) / 2] as number) : ((sorted[n / 2 - 1] as number) + (sorted[n / 2] as number)) / 2;
  const variance = n > 1 ? nums.reduce((acc, v) => acc + (v - mean) ** 2, 0) / (n - 1) : 0; // sample std (n-1)
  return { mean, median, std: n > 1 ? Math.sqrt(variance) : null, min: sorted[0] as number, max: sorted[n - 1] as number, count: n };
}

export interface SeedRun {
  seed: number;
  taskCount: number;
  metrics: Metrics;
  buckets: BucketResult[];
  objectiveTotal: number;
  objectiveComponents: Record<string, number>;
  bestCandidateIndex: number;
  // Savings versus the FCFS baseline for the same seed:
  avoidedOverflowExpenditure: number;
  totalCostSavings: number;
  relativeSavings: number | null;
  utilizationImprovementPp: number;
  negativeSavings: boolean;
  comparableService?: boolean;
}

export interface PairedStatistic {
  n: number;
  mean: number;
  std: number | null;
  standardError: number | null;
  median: number;
  /** Two-sided 95% t-interval for the mean paired difference; null when n < 2. */
  ci95Lower: number | null;
  ci95Upper: number | null;
  min: number;
  max: number;
  /** Counts of strictly positive, strictly negative and near-zero differences. */
  positives: number;
  negatives: number;
  ties: number;
  positiveRate: number | null;
  /** True when the 95% interval excludes zero (exploratory, not production evidence). */
  intervalExcludesZero: boolean;
}

export interface AlgorithmPairedStatistics {
  algorithm: AlgorithmId;
  label: string;
  pairs: number;
  /** Savings = baseline cost - candidate cost (positive means candidate is cheaper). */
  costSavings: PairedStatistic | null;
  overflowTokensSaved: PairedStatistic | null;
  comparableSavings: PairedStatistic | null;
  completedDelta: PairedStatistic | null;
  onTimeDelta: PairedStatistic | null;
  completionRateDeltaPp: PairedStatistic | null;
  deadlineComplianceDeltaPp: PairedStatistic | null;
}

export interface PairwiseStatistics {
  baseline: AlgorithmId;
  seedCount: number;
  algorithms: AlgorithmPairedStatistics[];
  note: string;
}

export interface AlgorithmBenchmark {
  algorithm: AlgorithmId;
  label: string;
  perSeed: SeedRun[];
  aggregates: Record<MetricKey, MetricAggregate | null>;
  meanAvoidedOverflow: number;
  meanTotalCostSavings: number;
  meanRelativeSavings: number | null;
  meanUtilizationImprovementPp: number;
  meanObjectiveTotal: number;
  meanComputeTimeMs: number;
  /** Paired 95% t-intervals versus FCFS (added for F9; optional for older saved snapshots). */
  pairedStatistics?: Omit<AlgorithmPairedStatistics, 'algorithm' | 'label'>;
}

/** Two-sided 95% Student-t critical values by degrees of freedom (Cornish-Fisher expansion above 30). */
export function tCritical95(df: number): number {
  const table = [
    12.706205, 4.302653, 3.182446, 2.776445, 2.570582, 2.446912, 2.364624, 2.306004, 2.262157, 2.228139,
    2.200985, 2.178813, 2.160369, 2.144787, 2.13145, 2.119905, 2.109816, 2.100922, 2.093024, 2.085963,
    2.079614, 2.073873, 2.068658, 2.063899, 2.059539, 2.055529, 2.051831, 2.048407, 2.04523, 2.042272,
  ];
  if (!Number.isFinite(df) || df < 1) return 1.959964;
  const d = Math.floor(df);
  if (d <= table.length) return table[d - 1]!;
  const z = 1.959963984540054;
  return z + (z ** 3 + z) / (4 * d)
    + (5 * z ** 5 + 16 * z ** 3 + 3 * z) / (96 * d ** 2)
    + (3 * z ** 7 + 19 * z ** 5 + 17 * z ** 3 - 15 * z) / (384 * d ** 3)
    + (79 * z ** 9 + 776 * z ** 7 + 1482 * z ** 5 - 1920 * z ** 3 - 945 * z) / (92160 * d ** 4);
}

export function pairedDifferenceStats(differences: number[], eps = 1e-12): PairedStatistic | null {
  const diffs = differences.filter((v) => Number.isFinite(v));
  const n = diffs.length;
  if (n === 0) return null;
  const { mean, median, std, min, max } = aggregate(diffs)!;
  const standardError = std === null ? null : std / Math.sqrt(n);
  const halfWidth = standardError === null ? null : tCritical95(n - 1) * standardError;
  const ci95Lower = halfWidth === null ? null : mean - halfWidth;
  const ci95Upper = halfWidth === null ? null : mean + halfWidth;
  const positives = diffs.filter((v) => v > eps).length;
  const negatives = diffs.filter((v) => v < -eps).length;
  const ties = n - positives - negatives;
  const intervalExcludesZero =
    std !== null && std > 0 && ci95Lower !== null && ci95Upper !== null && (ci95Lower > 0 || ci95Upper < 0);
  return {
    n,
    mean,
    std,
    standardError,
    ci95Lower,
    ci95Upper,
    median,
    min,
    max,
    positives,
    negatives,
    ties,
    positiveRate: n > 0 ? positives / n : null,
    intervalExcludesZero,
  };
}

export interface BenchmarkRequest {
  config: WorkloadConfig;
  /** When provided, identical imported tasks are used for every seed (only failure rolls vary). */
  customTasks?: Task[] | null;
  events: FailureEvent[];
  weights?: ObjectiveWeights;
  seeds: number[];
  onProgress?: (completedRuns: number, totalRuns: number, message: string) => void;
  shouldCancel?: () => boolean;
}

export interface BenchmarkOutput {
  engineVersion?: string;
  seeds: number[];
  baselineAlgorithm: AlgorithmId;
  algorithms: AlgorithmBenchmark[];
  /** Paired statistics versus FCFS for each algorithm (optional for older saved snapshots). */
  pairedStatistics?: PairwiseStatistics;
  config: WorkloadConfig;
  events: FailureEvent[];
  weights: ObjectiveWeights;
  taskSource: 'generated' | 'imported';
  taskCount: number;
  plannedRuns?: number;
  totalRuns: number;
  computeTimeMs: number;
  scenarioStats: {
    totalDemandTokens: number;
    totalAvailable: number;
    totalPrepaidCost: number;
    taskCount: number;
    spikeAdjustedTaskCount: number;
  };
  cancelled: boolean;
}

export interface SingleRunOutput {
  scenario: Scenario;
  results: AlgorithmResult[];
  benchmark: BenchmarkOutput;
}

export interface BenchmarkRunner {
  totalRuns: number;
  isDone(): boolean;
  isCancelled(): boolean;
  /** Advance by exactly one algorithm run. Safe to call repeatedly; cheap once done. */
  step(): { done: boolean; completed: number; total: number; message: string };
  cancel(): void;
  result(): BenchmarkOutput;
}

/**
 * Incremental benchmark runner. Each `step()` executes one algorithm on one seeded
 * scenario, which lets a Web Worker yield to the event loop between runs so a
 * cancellation message can be processed. All scenario setup is shared per seed.
 */
export function createBenchmarkRunner(request: BenchmarkRequest): BenchmarkRunner {
  const tStart = typeof performance !== 'undefined' ? performance.now() : Date.now();
  const weights = sanitizeWeights(request.weights ?? DEFAULT_OBJECTIVE_WEIGHTS);
  const seeds = [...new Set((request.seeds.length ? request.seeds : [request.config.seed])
    .map((seed) => sanitizeConfig({ ...request.config, seed }).seed))];
  if (seeds.length > MAX_SEEDS) throw new RangeError(`At most ${MAX_SEEDS} distinct benchmark seeds are supported.`);
  const totalRuns = seeds.length * ALGORITHMS.length;
  const taskSource: 'generated' | 'imported' = request.customTasks ? 'imported' : 'generated';
  const perAlgorithm: Record<AlgorithmId, SeedRun[]> = {
    fcfs: [],
    edf: [],
    'priority-greedy': [],
    'best-fit': [],
    'multi-objective': [],
    pcads: [],
  };

  let seedIndex = 0;
  let algIndex = 0;
  let completed = 0;
  let cancelled = false;
  let finished = false;

  interface SeedContext {
    seed: number;
    scenario: Scenario;
    results: Partial<Record<AlgorithmId, AlgorithmResult>>;
    matches: Partial<Record<AlgorithmId, boolean>>;
  }
  let ctx: SeedContext | null = null;

  let firstStats: BenchmarkOutput['scenarioStats'] | null = null;

  function finishSeed(): void {
    if (!ctx) return;
    const baseline = ctx.results.fcfs;
    if (baseline) {
      const b = baseline.metrics;
      for (const info of ALGORITHMS) {
        const r = ctx.results[info.id];
        if (!r) continue;
        const m = r.metrics;
        const avoided = b.overflowCost - m.overflowCost;
        const totalSavings = b.totalEstimatedCost - m.totalEstimatedCost;
        const relative = b.totalEstimatedCost > 0 ? totalSavings / b.totalEstimatedCost : null;
        perAlgorithm[info.id].push({
          seed: ctx.seed,
          taskCount: ctx.scenario.tasks.length,
          metrics: m,
          buckets: r.buckets,
          objectiveTotal: r.objective.total,
          objectiveComponents: r.objective.weighted as unknown as Record<string, number>,
          bestCandidateIndex: r.meta.bestCandidateIndex,
          avoidedOverflowExpenditure: avoided,
          totalCostSavings: totalSavings,
          relativeSavings: relative,
          utilizationImprovementPp: (m.capacityUtilization - b.capacityUtilization) * 100,
          comparableService: ctx.matches[info.id],
          negativeSavings: totalSavings < -1e-12,
        });
      }
    }
    ctx = null;
    algIndex = 0;
    seedIndex++;
  }

  function finalize(): void {
    finished = true;
    cancelled = true;
  }

  function step(): { done: boolean; completed: number; total: number; message: string } {
    if (finished) return { done: true, completed, total: totalRuns, message: 'Finished' };
    if (cancelled || request.shouldCancel?.()) {
      finalize();
      return { done: true, completed, total: totalRuns, message: 'Cancelled' };
    }
    if (seedIndex >= seeds.length) {
      finished = true;
      return { done: true, completed, total: totalRuns, message: 'Completed' };
    }

    if (!ctx) {
      const seed = seeds[seedIndex] as number;
      const cfg = sanitizeConfig({ ...request.config, seed });
      const tasks = request.customTasks ? request.customTasks : generateWorkload(cfg);
      const capacity = generateCapacity(cfg);
      const scenario = prepareScenario(cfg, capacity, tasks, request.events);
      if (!firstStats) {
        firstStats = {
          totalDemandTokens: scenario.totalDemandTokens,
          totalAvailable: scenario.totalAvailable,
          totalPrepaidCost: cfg.prepaidFixedCost,
          taskCount: scenario.tasks.length,
          spikeAdjustedTaskCount: scenario.spikeAdjustedTaskCount,
        };
      }
      ctx = { seed, scenario, results: {}, matches: {} };
      algIndex = 0;
    }

    const info = ALGORITHMS[algIndex] as (typeof ALGORITHMS)[number];
    const r = runAlgorithm(info.id, ctx.scenario, { includeDetails: false, includeOutcomes: true, weights });
    // Keep only the baseline outcomes for the current block. No task arrays cross the worker boundary.
    const baseline = info.id === 'fcfs' ? r : ctx.results.fcfs;
    ctx.matches[info.id] = matchedService(baseline?.taskOutcomes, r.taskOutcomes);
    if (info.id !== 'fcfs') delete r.taskOutcomes;
    ctx.results[info.id] = r;
    completed++;
    algIndex++;
    const message = `${info.label} · seed ${ctx.seed}`;
    request.onProgress?.(completed, totalRuns, message);
    if (algIndex >= ALGORITHMS.length) {
      finishSeed();
      if (seedIndex >= seeds.length) finished = true;
    }
    return { done: finished, completed, total: totalRuns, message };
  }

  function result(): BenchmarkOutput {
    const algorithms: AlgorithmBenchmark[] = ALGORITHMS.map((info) => {
      const perSeed = perAlgorithm[info.id];
      const aggregates = {} as Record<MetricKey, MetricAggregate | null>;
      for (const key of AGGREGATED_METRICS) {
        const values: number[] = [];
        for (const run of perSeed) {
          const v = run.metrics[key];
          if (v !== null && v !== undefined && Number.isFinite(v)) values.push(v);
        }
        aggregates[key] = aggregate(values);
      }
      const n = Math.max(1, perSeed.length);
      const meanAvoidedOverflow = perSeed.reduce((a, r) => a + r.avoidedOverflowExpenditure, 0) / n;
      const meanTotalCostSavings = perSeed.reduce((a, r) => a + r.totalCostSavings, 0) / n;
      const relValues = perSeed.map((r) => r.relativeSavings).filter((v): v is number => v !== null);
      const meanRelativeSavings = relValues.length > 0 ? relValues.reduce((a, b) => a + b, 0) / relValues.length : null;
      const meanUtilizationImprovementPp = perSeed.reduce((a, r) => a + r.utilizationImprovementPp, 0) / n;
      const meanObjectiveTotal = perSeed.reduce((a, r) => a + r.objectiveTotal, 0) / n;
      const meanComputeTimeMs = perSeed.reduce((a, r) => a + r.metrics.computeTimeMs, 0) / n;
      const baseBySeed = new Map(perAlgorithm.fcfs.map((r) => [r.seed, r]));
      const costDiffs: number[] = [];
      const overflowDiffs: number[] = [];
      const comparable: number[] = [];
      const completedCounts: number[] = [];
      const onTimeCounts: number[] = [];
      const completionDiffs: number[] = [];
      const deadlineDiffs: number[] = [];
      for (const run of perSeed) {
        const base = baseBySeed.get(run.seed);
        if (!base) continue;
        costDiffs.push(base.metrics.totalEstimatedCost - run.metrics.totalEstimatedCost);
        if (run.comparableService) comparable.push(run.totalCostSavings);
        completedCounts.push(run.metrics.completedTasks - base.metrics.completedTasks);
        onTimeCounts.push(run.metrics.onTimeCompleted - base.metrics.onTimeCompleted);
        overflowDiffs.push(base.metrics.overflowTokens - run.metrics.overflowTokens);
        completionDiffs.push((run.metrics.completionRate - base.metrics.completionRate) * 100);
        deadlineDiffs.push((run.metrics.deadlineCompliance - base.metrics.deadlineCompliance) * 100);
      }
      const pairedStatistics = {
        pairs: costDiffs.length,
        costSavings: pairedDifferenceStats(costDiffs),
        overflowTokensSaved: pairedDifferenceStats(overflowDiffs),
        comparableSavings: pairedDifferenceStats(comparable),
        completedDelta: pairedDifferenceStats(completedCounts),
        onTimeDelta: pairedDifferenceStats(onTimeCounts),
        completionRateDeltaPp: pairedDifferenceStats(completionDiffs),
        deadlineComplianceDeltaPp: pairedDifferenceStats(deadlineDiffs),
      };
      return {
        algorithm: info.id,
        label: info.label,
        perSeed,
        aggregates,
        meanAvoidedOverflow,
        meanTotalCostSavings,
        meanRelativeSavings,
        meanUtilizationImprovementPp,
        meanObjectiveTotal,
        meanComputeTimeMs,
        pairedStatistics,
      };
    });
    const pairedStatistics: PairwiseStatistics = {
      baseline: 'fcfs',
      seedCount: perAlgorithm.fcfs.length,
      algorithms: algorithms.map((a) => ({
        algorithm: a.algorithm,
        label: a.label,
        pairs: a.pairedStatistics?.pairs ?? 0,
        costSavings: a.pairedStatistics?.costSavings ?? null,
        overflowTokensSaved: a.pairedStatistics?.overflowTokensSaved ?? null,
        comparableSavings: a.pairedStatistics?.comparableSavings ?? null,
        completedDelta: a.pairedStatistics?.completedDelta ?? null,
        onTimeDelta: a.pairedStatistics?.onTimeDelta ?? null,
        completionRateDeltaPp: a.pairedStatistics?.completionRateDeltaPp ?? null,
        deadlineComplianceDeltaPp: a.pairedStatistics?.deadlineComplianceDeltaPp ?? null,
      })),
      note: 'Paired differences use identical seeds/scenarios and compare each algorithm against FCFS. 95% intervals use the two-sided Student-t critical value with n-1 degrees of freedom. Constant samples have a descriptive point interval only. Matched service requires nonempty accepted work and identical task, acceptance and on-time outcomes. This conditional subset may be biased. Multi-objective search is retrospective. Small samples can be unreliable and intervals describe this seeded synthetic sample only, not production traffic or statistical proof of superiority.',
    };
    const tEnd = typeof performance !== 'undefined' ? performance.now() : Date.now();
    return {
      engineVersion: ENGINE_VERSION,
      seeds: perAlgorithm.fcfs.map(run => run.seed),
      plannedRuns: totalRuns,
      baselineAlgorithm: 'fcfs',
      algorithms,
      pairedStatistics,
      config: sanitizeConfig(request.config),
      events: request.events,
      weights,
      taskSource,
      taskCount: firstStats?.taskCount ?? 0,
      totalRuns: completed,
      computeTimeMs: tEnd - tStart,
      scenarioStats: firstStats ?? {
        totalDemandTokens: 0,
        totalAvailable: 0,
        totalPrepaidCost: sanitizeConfig(request.config).prepaidFixedCost,
        taskCount: 0,
        spikeAdjustedTaskCount: 0,
      },
      cancelled: cancelled || !finished,
    };
  }

  return {
    totalRuns,
    isDone: () => finished,
    isCancelled: () => cancelled,
    step,
    cancel: () => {
      if (!finished) cancelled = true;
    },
    result,
  };
}

/**
 * Run all six algorithms on identical scenarios. For each seed, every algorithm
 * receives the same task list, the same bucket capacities, the same events and the
 * same objective weights. A new seed changes both the generated workload and the
 * failure rolls; imported workloads stay fixed across seeds.
 */
export function runBenchmark(request: BenchmarkRequest): BenchmarkOutput {
  const runner = createBenchmarkRunner(request);
  while (!runner.step().done) {
    // keep stepping synchronously
  }
  return runner.result();
}

/** Pick the result of an algorithm from the benchmark output (seed index 0 by default). */
export function pickSeedRun(benchmark: BenchmarkOutput, algorithm: AlgorithmId, seedIndex = 0): SeedRun | undefined {
  return benchmark.algorithms.find((a) => a.algorithm === algorithm)?.perSeed[seedIndex];
}

export function getAlgorithmBenchmark(benchmark: BenchmarkOutput, algorithm: AlgorithmId): AlgorithmBenchmark | undefined {
  return benchmark.algorithms.find((a) => a.algorithm === algorithm);
}

export function roundAggregate(value: number, digits = 4): number {
  return roundTo(value, digits);
}
