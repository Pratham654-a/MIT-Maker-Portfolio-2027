import { APP_VERSION, ENGINE_VERSION } from './version';
import type { BenchmarkOutput } from './benchmark';
import {
  ALGORITHMS,
  DEFAULT_OBJECTIVE_WEIGHTS,
  algorithmInfo,
  type AlgorithmId,
  type Metrics,
  type ObjectiveWeights,
  type Scenario,
} from './scheduler/model';
import { formatMoney, formatNumber, formatPercent, formatTokens } from './finance';

export type RecommendationObjective =
  | 'minimise-expenditure'
  | 'protect-deadlines'
  | 'prioritise-urgent'
  | 'reduce-wasted-capacity'
  | 'balanced';

export type RecommendationCriterion = 'expenditure' | 'deadlines' | 'priority' | 'capacityReuse' | 'completion' | 'compute';

export const RECOMMENDATION_CRITERIA: { key: RecommendationCriterion; label: string; description: string }[] = [
  { key: 'expenditure', label: 'Estimated expenditure', description: 'Lower baseline-relative overflow expenditure (FCFS estimated cost minus candidate estimated cost).' },
  { key: 'deadlines', label: 'Deadline protection', description: 'Share of tasks completed on or before their deadline.' },
  { key: 'priority', label: 'Urgent priority handling', description: 'Lower priority-weighted delay including a horizon penalty for unfinished tasks.' },
  { key: 'capacityReuse', label: 'Capacity reuse', description: 'Higher share of effective prepaid capacity consumed before it expires.' },
  { key: 'completion', label: 'Task completion', description: 'Share of tasks completed within the horizon.' },
  { key: 'compute', label: 'Compute overhead', description: 'Lower deterministic search overhead. Local wall time is reported separately.' },
];

export interface RecommendationObjectivePreset {
  id: RecommendationObjective;
  label: string;
  description: string;
  /** Weights used to score candidates for this objective (sum-normalised internally). */
  criteriaWeights: Record<RecommendationCriterion, number>;
  /** Service-quality guardrail tolerance: allowed drop in completion/deadline compliance vs FCFS (fraction). */
  constraintTolerance: number;
  /** Objective weights passed to the multi-objective scheduler when the user runs it with this objective. */
  schedulerWeights: ObjectiveWeights;
}

export const RECOMMENDATION_OBJECTIVES: Record<RecommendationObjective, RecommendationObjectivePreset> = {
  'minimise-expenditure': {
    id: 'minimise-expenditure',
    label: 'Minimise expenditure',
    description: 'Prioritises lower estimated scheduling cost while keeping completion and deadlines within a small tolerance of FCFS.',
    criteriaWeights: { expenditure: 1, deadlines: 0, priority: 0, capacityReuse: 0, completion: 0, compute: 0 },
    constraintTolerance: 0.02,
    schedulerWeights: { ...DEFAULT_OBJECTIVE_WEIGHTS, overflowCost: 1.4, unusedCapacity: 0.4, completionRate: 0.8 },
  },
  'protect-deadlines': {
    id: 'protect-deadlines',
    label: 'Protect deadlines',
    description: 'Prioritises on-time completion. No drop in completion or on-time rate versus FCFS is permitted.',
    criteriaWeights: { expenditure: 0.15, deadlines: 0.5, priority: 0.1, capacityReuse: 0.05, completion: 0.15, compute: 0.05 },
    constraintTolerance: 0,
    schedulerWeights: { ...DEFAULT_OBJECTIVE_WEIGHTS, deadlineViolations: 1.6, completionRate: 1.2, priorityDelay: 0.8, overflowCost: 0.6 },
  },
  'prioritise-urgent': {
    id: 'prioritise-urgent',
    label: 'Prioritise urgent work',
    description: 'Prioritises lower priority-weighted delay for urgent tasks while guarding completion and deadlines.',
    criteriaWeights: { expenditure: 0.15, deadlines: 0.2, priority: 0.4, capacityReuse: 0.05, completion: 0.15, compute: 0.05 },
    constraintTolerance: 0.02,
    schedulerWeights: { ...DEFAULT_OBJECTIVE_WEIGHTS, priorityDelay: 1.5, deadlineViolations: 1.1, overflowCost: 0.6 },
  },
  'reduce-wasted-capacity': {
    id: 'reduce-wasted-capacity',
    label: 'Reduce wasted capacity',
    description: 'Prioritises using prepaid capacity before it expires, with expenditure and service-quality guardrails.',
    criteriaWeights: { expenditure: 0.2, deadlines: 0.15, priority: 0.05, capacityReuse: 0.4, completion: 0.15, compute: 0.05 },
    constraintTolerance: 0.02,
    schedulerWeights: { ...DEFAULT_OBJECTIVE_WEIGHTS, unusedCapacity: 1.5, overflowCost: 0.8, completionRate: 0.8 },
  },
  balanced: {
    id: 'balanced',
    label: 'Balanced',
    description: 'Weights expenditure 25%, deadlines 20%, priority, capacity reuse and completion 15% each, and search overhead 10%.',
    criteriaWeights: { expenditure: 0.25, deadlines: 0.2, priority: 0.15, capacityReuse: 0.15, completion: 0.15, compute: 0.1 },
    constraintTolerance: 0.02,
    schedulerWeights: { ...DEFAULT_OBJECTIVE_WEIGHTS },
  },
};

export const OBJECTIVE_IDS: RecommendationObjective[] = [
  'minimise-expenditure',
  'protect-deadlines',
  'prioritise-urgent',
  'reduce-wasted-capacity',
  'balanced',
];

export function objectivePreset(id: RecommendationObjective): RecommendationObjectivePreset {
  return RECOMMENDATION_OBJECTIVES[id] ?? RECOMMENDATION_OBJECTIVES.balanced;
}

// ---------------------------------------------------------------------------
// Feature extraction
// ---------------------------------------------------------------------------

export interface WorkloadFeatures {
  taskCount: number;
  periods: number;
  bucketHours: number;
  totalDemandTokens: number;
  totalAvailable: number;
  totalReserved: number;
  /** Total task demand ÷ effective prepaid capacity. Null when capacity is zero. */
  demandToCapacityRatio: number | null;
  fixedUtilisation: number;
  /** 0–1 scarcity index: clamp(demandToCapacityRatio, 0, 1). */
  capacityScarcity: number;
  /** Mean buckets between arrival and deadline. Null when no tasks. */
  meanSlackBuckets: number | null;
  minSlackBuckets: number | null;
  /** Share of tasks with deadline − arrival ≤ 1 bucket. */
  tightDeadlineShare: number;
  /** Share of priority ≥ 4 tasks with slack ≤ 1 bucket. */
  urgentTightShare: number;
  /** 0–1 tightness index: 1 − clamp(meanSlack / max(1, periods − 1), 0, 1). */
  deadlineTightness: number;
  meanPriority: number;
  urgentShare: number;
  priorityCounts: Record<'p1' | 'p2' | 'p3' | 'p4' | 'p5', number>;
  flexibleShare: number;
  nonFlexibleShare: number;
  baseFailureRate: number;
  meanTaskFailureProbability: number;
  retryLimit: number;
  temporaryFailureEventCount: number;
  meanTaskTokens: number;
  medianTaskTokens: number;
  p90TaskTokens: number;
  taskSizeCv: number | null;
  maxToMeanTaskSize: number | null;
  /** 0–1 size spread index: clamp(taskSizeCv, 0, 1). */
  taskSizeSpread: number;
  /** Peak bucket incoming demand ÷ mean bucket incoming demand. Null when no demand. */
  arrivalBurstiness: number | null;
  arrivalCv: number | null;
  /** Demand-spike event count. */
  demandSpikeEventCount: number;
  /** 0–1 burstiness index from arrival concentration and spikes. */
  burstiness: number;
  /** Coefficient of variation of effective bucket capacity (std / mean). 0 when capacity is zero. */
  capacityVolatility: number;
  reducedBucketShare: number;
  exhaustedBucketCount: number;
  capacityReductionEventCount: number;
  /** Capacity-weighted mean bucket − demand-weighted mean bucket (positive = capacity earlier than demand). */
  capacityLeadPeriods: number | null;
  /** 0–1 expiring-capacity risk index from how early capacity sits relative to demand. */
  expiringCapacityRisk: number;
  /** Raw fractional slack info for display. */
  notes: string[];
}

function stats(values: number[]): { mean: number; std: number; median: number; p90: number; min: number; max: number } | null {
  const nums = values.filter((v) => Number.isFinite(v));
  if (nums.length === 0) return null;
  const sorted = [...nums].sort((a, b) => a - b);
  const n = sorted.length;
  const mean = nums.reduce((a, b) => a + b, 0) / n;
  const variance = n > 1 ? nums.reduce((a, v) => a + (v - mean) ** 2, 0) / (n - 1) : 0;
  const median = n % 2 === 1 ? sorted[(n - 1) / 2]! : ((sorted[n / 2 - 1]! + sorted[n / 2]!) / 2);
  const p90 = sorted[Math.min(n - 1, Math.max(0, Math.ceil(0.9 * n) - 1))]!;
  return { mean, std: Math.sqrt(variance), median, p90, min: sorted[0]!, max: sorted[n - 1]! };
}

function clamp01(v: number): number {
  if (!Number.isFinite(v)) return 0;
  return Math.max(0, Math.min(1, v));
}

/** Extract transparent workload/regime features from the prepared scenario. */
export function extractWorkloadFeatures(scenario: Scenario): WorkloadFeatures {
  const cfg = scenario.config;
  const tasks = scenario.tasks;
  const P = Math.max(1, cfg.periods);

  const demandRatio = scenario.totalAvailable > 0 ? scenario.totalDemandTokens / scenario.totalAvailable : null;
  const capacityScarcity = demandRatio === null ? 1 : clamp01(demandRatio);

  const slacks = tasks.map((t) => Math.max(0, t.deadline - t.arrivalTime));
  const slackStats = stats(slacks);
  const maxSlackSpan = Math.max(1, P - 1);
  const meanSlackBuckets = slackStats?.mean ?? null;
  const minSlackBuckets = slackStats?.min ?? null;
  const tightDeadlineShare = tasks.length > 0 ? tasks.filter((t) => t.deadline - t.arrivalTime <= 1).length / tasks.length : 0;
  const urgentTasks = tasks.filter((t) => t.priority >= 4);
  const urgentTightShare = urgentTasks.length > 0 ? urgentTasks.filter((t) => t.deadline - t.arrivalTime <= 1).length / urgentTasks.length : 0;
  const deadlineTightness = meanSlackBuckets === null ? 0 : clamp01(1 - clamp01(meanSlackBuckets / maxSlackSpan));

  const meanPriority = tasks.length > 0 ? tasks.reduce((a, t) => a + t.priority, 0) / tasks.length : 0;
  const urgentShare = tasks.length > 0 ? urgentTasks.length / tasks.length : 0;
  const priorityCounts = { p1: 0, p2: 0, p3: 0, p4: 0, p5: 0 };
  for (const t of tasks) {
    const key = `p${Math.max(1, Math.min(5, Math.round(t.priority)))}` as keyof typeof priorityCounts;
    priorityCounts[key]++;
  }
  const flexCount = tasks.filter((t) => t.flexible).length;
  const flexibleShare = tasks.length > 0 ? flexCount / tasks.length : 0;

  const failureProbs = tasks.map((t) => t.failureProbability);
  const meanTaskFailureProbability = failureProbs.length > 0 ? failureProbs.reduce((a, b) => a + b, 0) / failureProbs.length : 0;
  const temporaryFailureEventCount = scenario.events.filter((e) => e.type === 'temporary-failure').length;

  const tokenStats = stats(tasks.map((t) => t.tokens));
  const meanTaskTokens = tokenStats?.mean ?? 0;
  const taskSizeCv = tokenStats && tokenStats.mean > 0 ? tokenStats.std / tokenStats.mean : null;
  const maxToMeanTaskSize = tokenStats && tokenStats.mean > 0 ? tokenStats.max / tokenStats.mean : null;
  const taskSizeSpread = taskSizeCv === null ? 0 : clamp01(taskSizeCv);

  const demandByBucket = new Array<number>(P).fill(0);
  for (const t of tasks) {
    if (t.arrivalTime >= 0 && t.arrivalTime < P) demandByBucket[t.arrivalTime] = (demandByBucket[t.arrivalTime] ?? 0) + t.tokens;
  }
  const demandStats = stats(demandByBucket);
  const meanBucketDemand = demandStats?.mean ?? 0;
  const arrivalBurstiness = demandStats && meanBucketDemand > 0 ? demandStats.max / meanBucketDemand : null;
  const arrivalCv = demandStats && meanBucketDemand > 0 ? demandStats.std / meanBucketDemand : null;
  const demandSpikeEventCount = scenario.events.filter((e) => e.type === 'demand-spike').length;
  const burstiness = clamp01((arrivalBurstiness !== null ? Math.max(0, arrivalBurstiness - 1) / 2 : 0) + 0.25 * Math.min(2, demandSpikeEventCount));

  const bucketCaps = scenario.buckets.map((b) => b.available);
  const capStats = stats(bucketCaps);
  const capacityVolatility = capStats && capStats.mean > 0 ? capStats.std / capStats.mean : 0;
  const reducedBucketShare = P > 0 ? scenario.buckets.filter((b) => b.reductionFraction > 0).length / P : 0;
  const exhaustedBucketCount = scenario.buckets.filter((b) => b.exhausted).length;
  const capacityReductionEventCount = scenario.events.filter((e) => e.type === 'capacity-reduction' || e.type === 'resource-exhaustion').length;

  const totalCap = bucketCaps.reduce((a, b) => a + b, 0);
  const totalDem = demandByBucket.reduce((a, b) => a + b, 0);
  let capacityLeadPeriods: number | null = null;
  let expiringCapacityRisk = 0;
  if (totalCap > 0 && totalDem > 0) {
    const capMeanPeriod = scenario.buckets.reduce((a, b, i) => a + i * b.available, 0) / totalCap;
    const demMeanPeriod = demandByBucket.reduce((a, b, i) => a + i * b, 0) / totalDem;
    capacityLeadPeriods = capMeanPeriod - demMeanPeriod;
    expiringCapacityRisk = clamp01(capacityLeadPeriods / P);
  }

  const notes: string[] = [
    'Features are computed from the prepared deterministic scenario (same tasks, capacities and failure events every algorithm receives).',
  ];
  if (capacityLeadPeriods !== null && capacityLeadPeriods > 0.5) {
    notes.push('Prepaid capacity is weighted toward earlier buckets than demand, so some capacity may expire before flexible work arrives.');
  }
  if (scenario.totalAvailable <= 0) notes.push('No effective prepaid capacity is available; every processed token would use overflow.');

  return {
    taskCount: tasks.length,
    periods: P,
    bucketHours: cfg.bucketHours,
    totalDemandTokens: scenario.totalDemandTokens,
    totalAvailable: scenario.totalAvailable,
    totalReserved: scenario.totalReserved,
    demandToCapacityRatio: demandRatio,
    fixedUtilisation: cfg.fixedUtilisation,
    capacityScarcity,
    meanSlackBuckets,
    minSlackBuckets,
    tightDeadlineShare,
    urgentTightShare,
    deadlineTightness,
    meanPriority,
    urgentShare,
    priorityCounts,
    flexibleShare,
    nonFlexibleShare: 1 - flexibleShare,
    baseFailureRate: cfg.failureRate,
    meanTaskFailureProbability,
    retryLimit: cfg.retryLimit,
    temporaryFailureEventCount,
    meanTaskTokens,
    medianTaskTokens: tokenStats?.median ?? 0,
    p90TaskTokens: tokenStats?.p90 ?? 0,
    taskSizeCv,
    maxToMeanTaskSize,
    taskSizeSpread,
    arrivalBurstiness,
    arrivalCv,
    demandSpikeEventCount,
    burstiness,
    capacityVolatility,
    reducedBucketShare,
    exhaustedBucketCount,
    capacityReductionEventCount,
    capacityLeadPeriods,
    expiringCapacityRisk,
    notes,
  };
}

export interface FeatureDescription {
  key: string;
  label: string;
  value: number | string | null;
  display: string;
  meaning: string;
}

export function describeFeatures(f: WorkloadFeatures): FeatureDescription[] {
  return [
    { key: 'demandToCapacityRatio', label: 'Demand / capacity ratio', value: f.demandToCapacityRatio, display: f.demandToCapacityRatio === null ? 'N/A (no capacity)' : `${formatNumber(f.demandToCapacityRatio, 2)}×`, meaning: 'Total task token demand divided by effective prepaid capacity.' },
    { key: 'deadlineTightness', label: 'Deadline tightness', value: f.deadlineTightness, display: `${formatPercent(f.deadlineTightness)}`, meaning: `Share of the maximum slack range used; mean slack ${f.meanSlackBuckets === null ? 'N/A' : formatNumber(f.meanSlackBuckets, 2)} buckets, tight-share ${formatPercent(f.tightDeadlineShare)}.` },
    { key: 'priority', label: 'Priority profile', value: f.urgentShare, display: `${formatPercent(f.urgentShare)} urgent · mean ${formatNumber(f.meanPriority, 2)}`, meaning: 'Share of priority 4–5 tasks and mean priority (1–5).' },
    { key: 'flexibleShare', label: 'Flexible share', value: f.flexibleShare, display: formatPercent(f.flexibleShare), meaning: 'Share of tasks that may be deferred or reordered; non-flexible work is fixed.' },
    { key: 'failure', label: 'Failure assumptions', value: f.meanTaskFailureProbability, display: `${formatPercent(f.meanTaskFailureProbability)} per attempt · ${f.retryLimit} retries`, meaning: `Base rate ${formatPercent(f.baseFailureRate)}; ${f.temporaryFailureEventCount} temporary-failure event(s).` },
    { key: 'capacityVolatility', label: 'Capacity volatility', value: f.capacityVolatility, display: formatNumber(f.capacityVolatility, 3), meaning: `Coefficient of variation of effective bucket capacity; ${f.exhaustedBucketCount} exhausted bucket(s), ${f.capacityReductionEventCount} reduction event(s).` },
    { key: 'taskSizeSpread', label: 'Task size distribution', value: f.taskSizeSpread, display: `mean ${formatTokens(f.meanTaskTokens)} · p90 ${formatTokens(f.p90TaskTokens)} · CV ${f.taskSizeCv === null ? 'N/A' : formatNumber(f.taskSizeCv, 2)}`, meaning: 'Central tendency and spread of token demand per task.' },
    { key: 'burstiness', label: 'Arrival burstiness', value: f.burstiness, display: `${f.arrivalBurstiness === null ? 'N/A' : `${formatNumber(f.arrivalBurstiness, 2)}× peak/mean`}`, meaning: `Peak bucket demand vs mean bucket demand; ${f.demandSpikeEventCount} demand-spike event(s).` },
    { key: 'expiringCapacityRisk', label: 'Expiring capacity risk', value: f.expiringCapacityRisk, display: formatPercent(f.expiringCapacityRisk), meaning: `Capacity sits ${f.capacityLeadPeriods === null ? 'N/A' : formatNumber(f.capacityLeadPeriods, 2)} bucket(s) ${f.capacityLeadPeriods !== null && f.capacityLeadPeriods >= 0 ? 'earlier' : 'later'} than demand on average.` },
  ];
}

// ---------------------------------------------------------------------------
// Mode B: explainable heuristic recommendation
// ---------------------------------------------------------------------------

function clampScore(v: number): number {
  return Number.isFinite(v) ? Math.max(0, Math.min(1, v)) : 0;
}

function heuristicAffinities(id: AlgorithmId, f: WorkloadFeatures): Record<RecommendationCriterion, number> {
  const sc = f.capacityScarcity;
  const tight = f.deadlineTightness;
  const urg = f.urgentShare;
  const flex = f.flexibleShare;
  const exp = f.expiringCapacityRisk;
  const vol = clamp01(f.capacityVolatility);
  const burst = f.burstiness;
  const spread = f.taskSizeSpread;
  const fail = clamp01(f.baseFailureRate * 2.5 + f.temporaryFailureEventCount * 0.1);

  const base = (): Record<RecommendationCriterion, number> => ({
    expenditure: 0.5,
    deadlines: 0.5,
    priority: 0.5,
    capacityReuse: 0.45,
    completion: 0.5,
    compute: 0.95,
  });

  switch (id) {
    case 'fcfs':
      return base();
    case 'edf':
      return {
        expenditure: clampScore(0.52 - 0.04 * burst),
        deadlines: clampScore(0.55 + 0.35 * tight + 0.1 * sc),
        priority: clampScore(0.35 + 0.05 * urg),
        capacityReuse: clampScore(0.45 + 0.05 * flex),
        completion: clampScore(0.55 + 0.25 * tight),
        compute: 0.9,
      };
    case 'priority-greedy':
      return {
        expenditure: clampScore(0.5 - 0.12 * sc - 0.05 * burst),
        deadlines: clampScore(0.55 + 0.12 * tight),
        priority: clampScore(0.5 + 0.45 * urg),
        capacityReuse: clampScore(0.42 + 0.05 * flex),
        completion: clampScore(0.55 + 0.1 * urg),
        compute: 0.9,
      };
    case 'best-fit':
      return {
        expenditure: clampScore(0.52 + 0.16 * sc + 0.08 * spread - 0.05 * fail),
        deadlines: clampScore(0.52 + 0.2 * tight),
        priority: clampScore(0.42 + 0.08 * urg),
        capacityReuse: clampScore(0.5 + 0.3 * exp + 0.15 * flex + 0.1 * vol),
        completion: clampScore(0.55 + 0.2 * sc + 0.05 * spread),
        compute: 0.85,
      };
    case 'multi-objective':
      return {
        expenditure: clampScore(0.5 + 0.2 * sc + 0.1 * tight - 0.05 * burst),
        deadlines: clampScore(0.55 + 0.35 * tight + 0.1 * urg),
        priority: clampScore(0.5 + 0.35 * urg + 0.1 * tight),
        capacityReuse: clampScore(0.5 + 0.25 * exp + 0.2 * flex + 0.1 * vol),
        completion: clampScore(0.55 + 0.25 * tight + 0.15 * fail),
        compute: 0.4,
      };
    case 'pcads':
      return {
        expenditure: clampScore(0.55 + 0.22 * sc + 0.12 * exp + 0.08 * vol - 0.06 * burst),
        deadlines: clampScore(0.56 + 0.24 * tight + 0.08 * sc),
        priority: clampScore(0.45 + 0.12 * urg),
        capacityReuse: clampScore(0.55 + 0.3 * exp + 0.22 * flex + 0.12 * vol),
        completion: clampScore(0.55 + 0.2 * tight + 0.1 * flex),
        compute: 0.55,
      };
  }
}

export const HEURISTIC_RULES: string[] = [
  'Each algorithm receives a transparent affinity score (0–1) per criterion as a simple formula of workload features; scores are priors, not measured performance.',
  'Affinity scores are combined with the selected objective weights (normalised to sum 1). Higher is better.',
  'The multi-objective algorithm receives no bonus; its lower compute affinity reflects evaluating six candidates per bucket simulation.',
  'If the best non-FCFS candidate does not beat FCFS by at least 0.02 score points, FCFS is recommended with a "no expected improvement" verdict.',
  'Candidates within 0.015 score points of the recommended score are reported as a tie.',
  'This mode never simulates the candidates; switch to retrospective benchmark mode (or run the Simulation Lab benchmark) for measured comparisons on the current workload.',
];

export interface HeuristicCandidate {
  algorithm: AlgorithmId;
  label: string;
  criterionScores: Record<RecommendationCriterion, number>;
  weightedScore: number;
  rank: number;
  tieWithTop: boolean;
  rationale: string;
}

// ---------------------------------------------------------------------------
// Mode A: retrospective benchmark selection
// ---------------------------------------------------------------------------

export interface BenchmarkCandidate {
  algorithm: AlgorithmId;
  label: string;
  eligible: boolean;
  eligibilityIssues: string[];
  criterionScores: Record<RecommendationCriterion, number>;
  weightedScore: number;
  rank: number;
  tieWithTop: boolean;
  meanTotalCostSavings: number;
  savingsStd: number | null;
  savingsMin: number;
  savingsMax: number;
  meanRelativeSavings: number | null;
  seedsImproved: number;
  seedsTotal: number;
  meanCompletionRate: number;
  meanDeadlineCompliance: number;
  meanUnusedPrepaid: number;
  meanUtilization: number;
  meanPriorityWeightedDelay: number;
  meanOverflowTokens: number;
  meanComputeTimeMs: number;
  negativeSavings: boolean;
  tradeoffs: string[];
}

export interface RecommendationAlternative {
  algorithm: AlgorithmId;
  label: string;
  rank: number;
  eligible: boolean;
  score: number | null;
  tieWithTop: boolean;
  summary: string;
  tradeoffs: string[];
  benchmark?: BenchmarkCandidate;
  heuristic?: HeuristicCandidate;
}

export interface RecommendationResult {
  app: string;
  appVersion: string;
  engineVersion: string;
  mode: 'retrospective-benchmark' | 'predictive-heuristic';
  modeLabel: string;
  retrospective: boolean;
  objective: RecommendationObjective;
  objectiveLabel: string;
  objectiveDescription: string;
  recommendedAlgorithm: AlgorithmId;
  recommendedLabel: string;
  confidence: 'low' | 'moderate' | 'high';
  confidenceReason: string;
  isTie: boolean;
  tiedWith: AlgorithmId[];
  noImprovement: boolean;
  negativeSavingsFlag: boolean;
  criteriaWeights: Record<RecommendationCriterion, number>;
  criteria: { key: RecommendationCriterion; label: string; weight: number; description: string }[];
  features: WorkloadFeatures;
  featureList: FeatureDescription[];
  alternatives: RecommendationAlternative[];
  reasons: string[];
  tradeoffs: string[];
  constraints: string[];
  limitations: string[];
  heuristicRules: string[];
  benchmarkSeeds: number[];
  benchmarkApplied: boolean;
  benchmarkInapplicableReasons: string[];
  inputs: {
    tolerance: number;
    tieEpsilon: number;
    heuristicMinImprovement: number;
  };
}

const HEURISTIC_MIN_IMPROVEMENT = 0.02;
const TIE_EPSILON_HEURISTIC = 0.015;
const TIE_EPSILON_BENCHMARK = 0.005;

/** Mark the selected policy only if another eligible candidate shares its score. */
function markTies<T extends { algorithm: AlgorithmId; weightedScore: number; tieWithTop: boolean }>(
  eligible: T[], chosen: T, epsilon: number,
): AlgorithmId[] {
  const others = eligible.filter(c => c !== chosen && Math.abs(c.weightedScore - chosen.weightedScore) <= epsilon);
  for (const c of eligible) c.tieWithTop = others.length > 0 && (c === chosen || others.includes(c));
  return others.map(c => c.algorithm);
}

function normaliseWeights(w: Record<RecommendationCriterion, number>): Record<RecommendationCriterion, number> {
  const total = Object.values(w).reduce((a, b) => a + (Number.isFinite(b) ? Math.max(0, b) : 0), 0);
  const out = {} as Record<RecommendationCriterion, number>;
  for (const c of RECOMMENDATION_CRITERIA) {
    out[c.key] = total > 0 ? Math.max(0, w[c.key] ?? 0) / total : 1 / RECOMMENDATION_CRITERIA.length;
  }
  return out;
}

function weightedScore(scores: Record<RecommendationCriterion, number>, weights: Record<RecommendationCriterion, number>): number {
  let total = 0;
  for (const c of RECOMMENDATION_CRITERIA) total += (weights[c.key] ?? 0) * (scores[c.key] ?? 0);
  return total;
}

function heuristicRationale(id: AlgorithmId, f: WorkloadFeatures): string {
  const scarcity = f.capacityScarcity >= 0.8 ? 'capacity is scarce relative to demand' : f.capacityScarcity <= 0.4 ? 'capacity is ample relative to demand' : 'capacity is moderately matched to demand';
  const tight = f.deadlineTightness >= 0.6 ? 'deadlines are tight' : f.deadlineTightness <= 0.3 ? 'deadlines are loose' : 'deadlines are moderately tight';
  const urgency = f.urgentShare >= 0.15 ? 'a notable urgent share exists' : 'urgent work is limited';
  const flexibility = f.flexibleShare >= 0.5 ? 'most work is flexible' : 'much work is non-flexible';
  switch (id) {
    case 'fcfs':
      return `Neutral arrival-order baseline; protects nothing explicitly (${scarcity}, ${tight}).`;
    case 'edf':
      return `Deadline-first ordering fits situations where ${tight}; ignores priority and tends to use overflow late for due tasks.`;
    case 'priority-greedy':
      return `Priority-first ordering fits when ${urgency}; can spend overflow early for urgent tasks when ${scarcity}.`;
    case 'best-fit':
      return `Capacity-aware fit prefers tasks that fit the current bucket; strongest when ${scarcity} and ${flexibility}, or when capacity sits early (expiring risk ${formatPercent(f.expiringCapacityRisk)}).`;
    case 'multi-objective':
      return `Weighted multi-criteria scoring with bounded local search over six candidates; balances competing goals when ${tight} with ${urgency}, at higher compute cost.`;
    case 'pcads':
      return `Proactively defers eligible flexible work within a bounded horizon when a known later bucket has more prepaid room and the weighted deadline/waiting risk stays low; fits when ${scarcity} and ${flexibility} with expiring-capacity risk ${formatPercent(f.expiringCapacityRisk)}.`;
  }
}

function buildHeuristicRecommendation(features: WorkloadFeatures, objective: RecommendationObjectivePreset, _scenario: Scenario, benchmarkInapplicableReasons: string[]): RecommendationResult {
  const weights = normaliseWeights(objective.criteriaWeights);
  const candidates: HeuristicCandidate[] = ALGORITHMS.map((info) => {
    const criterionScores = heuristicAffinities(info.id, features);
    return {
      algorithm: info.id,
      label: info.label,
      criterionScores,
      weightedScore: weightedScore(criterionScores, weights),
      rank: 0,
      tieWithTop: false,
      rationale: heuristicRationale(info.id, features),
    };
  });
  const sorted = [...candidates].sort((a, b) => b.weightedScore - a.weightedScore || ALGORITHMS.findIndex((x) => x.id === a.algorithm) - ALGORITHMS.findIndex((x) => x.id === b.algorithm));
  sorted.forEach((c, i) => (c.rank = i + 1));
  const top = sorted[0]!;
  const fcfs = candidates.find((c) => c.algorithm === 'fcfs')!;
  const beatFcfs = top.algorithm !== 'fcfs' && top.weightedScore - fcfs.weightedScore >= HEURISTIC_MIN_IMPROVEMENT;
  const chosen = beatFcfs ? top : fcfs;
  const tiedWith = markTies(sorted, chosen, TIE_EPSILON_HEURISTIC);
  const noImprovement = !beatFcfs;

  const alternatives: RecommendationAlternative[] = sorted.map((c) => ({
    algorithm: c.algorithm,
    label: c.label,
    rank: c.rank,
    eligible: true,
    score: c.weightedScore,
    tieWithTop: c.tieWithTop,
    summary: `${c.rationale} Weighted heuristic score ${c.weightedScore.toFixed(3)} / 1.000.`,
    tradeoffs: heuristicTradeoffs(c.algorithm, features),
    heuristic: c,
  }));

  const reasons: string[] = [];
  reasons.push(`${objective.label}: criterion weights ${RECOMMENDATION_CRITERIA.map((c) => `${c.key} ${(weights[c.key] * 100).toFixed(0)}%`).join(', ')}.`);
  if (noImprovement) {
    reasons.push(`No non-FCFS candidate beat FCFS by the 0.02 score margin (best candidate ${top.label} scored ${top.weightedScore.toFixed(3)} vs FCFS ${fcfs.weightedScore.toFixed(3)}). FCFS is the conservative recommendation under this heuristic.`);
  } else {
    reasons.push(`${chosen.label} has the highest weighted heuristic score (${chosen.weightedScore.toFixed(3)}) versus FCFS ${fcfs.weightedScore.toFixed(3)} and no complex-algorithm bonus is applied.`);
  }
  reasons.push(`Key regime signals: demand/capacity ${features.demandToCapacityRatio === null ? 'N/A' : `${features.demandToCapacityRatio.toFixed(2)}×`}, deadline tightness ${formatPercent(features.deadlineTightness)}, urgent share ${formatPercent(features.urgentShare)}, flexible share ${formatPercent(features.flexibleShare)}, expiring-capacity risk ${formatPercent(features.expiringCapacityRisk)}.`);
  if (tiedWith.length > 0) {
    reasons.push(`Tie detected within ${TIE_EPSILON_HEURISTIC.toFixed(3)} score points: ${[chosen.algorithm, ...tiedWith].map((a) => algorithmInfo(a).label).join(', ')}. The FCFS fallback still applies below the improvement margin.`);
  }

  const tradeoffs = [
    ...heuristicTradeoffs(chosen.algorithm, features),
    ...(tiedWith.length > 0 ? ['Tied candidates may behave differently once simulated; run the comparative benchmark before adopting.'] : []),
  ];

  return {
    app: 'TokenFlux',
    appVersion: APP_VERSION,
    engineVersion: ENGINE_VERSION,
    mode: 'predictive-heuristic',
    modeLabel: 'Explainable heuristic (not trained on data)',
    retrospective: false,
    objective: objective.id,
    objectiveLabel: objective.label,
    objectiveDescription: objective.description,
    recommendedAlgorithm: chosen.algorithm,
    recommendedLabel: chosen.label,
    confidence: 'low',
    confidenceReason: 'Heuristic prior only: scores are hand-specified formulas of scenario features, not validated predictions. Run a multi-seed benchmark for measured evidence.',
    isTie: tiedWith.length > 0,
    tiedWith,
    noImprovement,
    negativeSavingsFlag: false,
    criteriaWeights: weights,
    criteria: RECOMMENDATION_CRITERIA.map((c) => ({ ...c, weight: weights[c.key] })),
    features,
    featureList: describeFeatures(features),
    alternatives,
    reasons,
    tradeoffs,
    constraints: [
      `Service-quality guardrail for benchmark mode: candidate mean completion rate and on-time completion may not fall below FCFS by more than ${(objective.constraintTolerance * 100).toFixed(1)} percentage points.`,
      'Heuristic mode cannot enforce service-quality constraints without simulation; treat it as a shortlist and verify with a benchmark.',
    ],
    limitations: [
      'Explainable heuristic mode is not a trained machine-learning model and has not been fitted to external data; it encodes explicit prior expectations about policy behaviour.',
      'It does not run simulations, so it reports no measured savings, no dispersion and no service-quality check.',
      'Features collapse the workload to summary statistics and ignore individual task structure.',
      'Only the six existing algorithms (including PCADS) are considered; no algorithm is assumed to be best across scenarios.',
    ],
    heuristicRules: HEURISTIC_RULES,
    benchmarkSeeds: [],
    benchmarkApplied: false,
    benchmarkInapplicableReasons,
    inputs: { tolerance: objective.constraintTolerance, tieEpsilon: TIE_EPSILON_HEURISTIC, heuristicMinImprovement: HEURISTIC_MIN_IMPROVEMENT },
  };
}

function heuristicTradeoffs(id: AlgorithmId, _f: WorkloadFeatures): string[] {
  switch (id) {
    case 'fcfs':
      return ['Arrival order can let flexible work crowd out urgent tasks and delay deadline protection.', 'No explicit capacity-shape awareness beyond due-date overflow.'];
    case 'edf':
      return ['Ignores priority when deadlines are equal or loose; urgent tasks may wait behind earlier-deadline low-priority work.', 'Overflow may be used only in the deadline bucket'];
    case 'priority-greedy':
      return ['Urgent-first overflow can increase overflow expenditure when capacity is scarce.', 'Lower-priority work can be deferred even when cheap prepaid capacity later expires unused.'];
    case 'best-fit':
      return ['Assumes the capacity profile is known in advance; may behave less predictably if capacity changes unexpectedly.', 'Required-rate ordering can be myopic about future arrivals.'];
    case 'multi-objective':
      return ['Evaluates six candidate parameter sets, so compute time is higher.', 'Weighted objective is a heuristic score; no global optimality guarantee.'];
    case 'pcads':
      return ['Deferral depends on the known future prepaid capacity profile; unexpected arrivals or capacity changes can erase its benefit.', 'Bounded proactive deferrals and horizon make it heuristic; decision traces should be reviewed for local effects.'];
  }
}

/** Check whether benchmark outputs match the current scenario assumptions. */
export function benchmarkApplicability(benchmark: BenchmarkOutput | null | undefined, scenario: Scenario, tasksImported: boolean): { applicable: boolean; reasons: string[] } {
  if (!benchmark) return { applicable: false, reasons: ['No benchmark has been run for this experiment yet.'] };
  const reasons: string[] = [];
  const cfg = scenario.config;
  const bCfg = benchmark.config;
  if (benchmark.engineVersion !== ENGINE_VERSION) reasons.push('Benchmark engine version differs. Rerun for comparable random streams.');
  if (benchmark.algorithms.length !== ALGORITHMS.length || new Set(benchmark.seeds).size !== benchmark.seeds.length) {
    reasons.push('Duplicate seeds or unexpected candidate count.');
  }
  if (tasksImported || benchmark.taskSource === 'imported') {
    reasons.push('Imported task lists cannot be verified against the generated scenario; retrospective selection requires the benchmark generated from this scenario.');
  }
  const pairs: [string, number | string, number | string][] = [
    ['taskCount', bCfg.taskCount, cfg.taskCount],
    ['periods', bCfg.periods, cfg.periods],
    ['totalCapacity', bCfg.totalCapacity, cfg.totalCapacity],
    ['meanTokens', bCfg.meanTokens, cfg.meanTokens],
    ['flexRatio', bCfg.flexRatio, cfg.flexRatio],
    ['urgentRatio', bCfg.urgentRatio, cfg.urgentRatio],
    ['failureRate', bCfg.failureRate, cfg.failureRate],
    ['retryLimit', bCfg.retryLimit, cfg.retryLimit],
    ['capacityDistribution', bCfg.capacityDistribution, cfg.capacityDistribution],
    ['arrivalProfile', bCfg.arrivalProfile, cfg.arrivalProfile],
    ['overflowPrice', bCfg.overflowPricePerMillion, cfg.overflowPricePerMillion],
    ['prepaidFixedCost', bCfg.prepaidFixedCost, cfg.prepaidFixedCost],
  ];
  for (const [name, a, b] of pairs) {
    if (a !== b) reasons.push(`Benchmark configuration differs in ${name} (${String(a)} vs current ${String(b)}).`);
  }
  if (bCfg.seed !== cfg.seed) reasons.push(`Benchmark base seed ${bCfg.seed} differs from current seed ${cfg.seed}.`);
  for (const key of Object.keys(cfg) as (keyof typeof cfg)[]) {
    if (JSON.stringify(cfg[key]) !== JSON.stringify(bCfg[key]) && !pairs.some(([name]) => name === key) && key !== 'seed') {
      reasons.push(`Benchmark configuration differs in ${key}.`);
    }
  }
  if (benchmark.cancelled || ALGORITHMS.some(({ id }) => {
    const runs = benchmark.algorithms.find((a) => a.algorithm === id)?.perSeed;
    return !runs || runs.length !== benchmark.seeds.length || runs.some((run, i) => run.seed !== benchmark.seeds[i]);
  })) reasons.push('Benchmark is incomplete or cancelled.');
  if (JSON.stringify(benchmark.events) !== JSON.stringify(scenario.events)) reasons.push('Benchmark failure events differ from the current experiment events.');
  if (benchmark.seeds.length === 0) reasons.push('Benchmark contains no seeds.');
  return { applicable: reasons.length === 0, reasons };
}

function buildBenchmarkRecommendation(
  benchmark: BenchmarkOutput,
  features: WorkloadFeatures,
  objective: RecommendationObjectivePreset,
  scenario: Scenario,
): RecommendationResult {
  const weights = normaliseWeights(objective.criteriaWeights);
  const currency = scenario.config.currency;
  const base = benchmark.algorithms.find((a) => a.algorithm === 'fcfs');
  if (!base) {
    return buildHeuristicRecommendation(features, objective, scenario, ['Benchmark is missing the FCFS baseline.']);
  }
  const baseCompletion = base.aggregates.completionRate?.mean ?? 0;
  const baseDeadline = base.aggregates.deadlineCompliance?.mean ?? 0;

  // Raw criterion metrics per algorithm: higher-is-better except where noted.
  const raw = benchmark.algorithms.map((a) => {
    const savings = a.perSeed.map((r) => r.totalCostSavings);
    const meanSavings = savings.length > 0 ? savings.reduce((x, y) => x + y, 0) / savings.length : 0;
    const savingsStd = a.pairedStatistics?.costSavings?.std ?? null;
    const completion = a.aggregates.completionRate?.mean ?? 0;
    const deadline = a.aggregates.deadlineCompliance?.mean ?? 0;
    const priorityDelay = a.aggregates.meanPriorityWeightedDelay?.mean ?? 0;
    const utilization = a.aggregates.capacityUtilization?.mean ?? 0;
    const compute = a.perSeed[0]?.objectiveComponents.computationOverhead ?? 0;
    return {
      a,
      savings,
      meanSavings,
      savingsStd,
      savingsMin: savings.length > 0 ? Math.min(...savings) : 0,
      savingsMax: savings.length > 0 ? Math.max(...savings) : 0,
      seedsImproved: savings.filter((v) => v > 1e-12).length,
      seedsTotal: savings.length,
      completion,
      deadline,
      priorityDelay,
      utilization,
      unusedPrepaid: a.aggregates.unusedPrepaid?.mean ?? 0,
      overflowTokens: a.aggregates.overflowTokens?.mean ?? 0,
      compute,
    };
  });

  const range = (values: number[]): { min: number; max: number } => ({ min: Math.min(...values), max: Math.max(...values) });
  const normHigher = (v: number, r: { min: number; max: number }): number => (r.max - r.min <= 1e-12 ? 1 : (v - r.min) / (r.max - r.min));
  const normLower = (v: number, r: { min: number; max: number }): number => (r.max - r.min <= 1e-12 ? 1 : (r.max - v) / (r.max - r.min));

  const rSavings = range(raw.map((x) => x.meanSavings));
  const rDeadline = range(raw.map((x) => x.deadline));
  const rPriority = range(raw.map((x) => x.priorityDelay));
  const rUtil = range(raw.map((x) => x.utilization));
  const rCompletion = range(raw.map((x) => x.completion));
  const rCompute = range(raw.map((x) => x.compute));

  const candidates: BenchmarkCandidate[] = raw.map((x) => {
    const criterionScores: Record<RecommendationCriterion, number> = {
      expenditure: normHigher(x.meanSavings, rSavings),
      deadlines: normHigher(x.deadline, rDeadline),
      priority: normLower(x.priorityDelay, rPriority),
      capacityReuse: normHigher(x.utilization, rUtil),
      completion: normHigher(x.completion, rCompletion),
      compute: normLower(x.compute, rCompute),
    };
    const issues: string[] = [];
    const tol = objective.constraintTolerance + 1e-12;
    if (x.completion < baseCompletion - tol) {
      issues.push(`Mean completion rate ${formatPercent(x.completion)} is below FCFS ${formatPercent(baseCompletion)} by more than ${(objective.constraintTolerance * 100).toFixed(1)} pp.`);
    }
    if (x.deadline < baseDeadline - tol) {
      issues.push(`Mean on-time completion ${formatPercent(x.deadline)} is below FCFS ${formatPercent(baseDeadline)} by more than ${(objective.constraintTolerance * 100).toFixed(1)} pp.`);
    }
    return {
      algorithm: x.a.algorithm,
      label: x.a.label,
      eligible: issues.length === 0,
      eligibilityIssues: issues,
      criterionScores,
      weightedScore: 0,
      rank: 0,
      tieWithTop: false,
      meanTotalCostSavings: x.meanSavings,
      savingsStd: x.savingsStd,
      savingsMin: x.savingsMin,
      savingsMax: x.savingsMax,
      meanRelativeSavings: x.a.meanRelativeSavings,
      seedsImproved: x.seedsImproved,
      seedsTotal: x.seedsTotal,
      meanCompletionRate: x.completion,
      meanDeadlineCompliance: x.deadline,
      meanUnusedPrepaid: x.unusedPrepaid,
      meanUtilization: x.utilization,
      meanPriorityWeightedDelay: x.priorityDelay,
      meanOverflowTokens: x.overflowTokens,
      meanComputeTimeMs: x.a.meanComputeTimeMs,
      negativeSavings: x.meanSavings < -1e-12,
      tradeoffs: benchmarkTradeoffs(x.a.algorithm, x.meanSavings, x.completion, x.deadline, currency, x.seedsImproved, x.seedsTotal),
    };
  });

  for (const c of candidates) c.weightedScore = weightedScore(c.criterionScores, weights);
  const eligible = candidates.filter((c) => c.eligible);
  const sortedEligible = [...eligible].sort(
    (a, b) => b.weightedScore - a.weightedScore || b.meanTotalCostSavings - a.meanTotalCostSavings || ALGORITHMS.findIndex((x) => x.id === a.algorithm) - ALGORITHMS.findIndex((x) => x.id === b.algorithm),
  );
  const ineligible = candidates.filter((c) => !c.eligible).sort((a, b) => b.weightedScore - a.weightedScore);
  sortedEligible.forEach((c, i) => (c.rank = i + 1));
  ineligible.forEach((c, i) => (c.rank = sortedEligible.length + i + 1));

  const top = sortedEligible[0] ?? candidates.find((c) => c.algorithm === 'fcfs')!;
  const fcfs = candidates.find((c) => c.algorithm === 'fcfs')!;
  // Prefer baseline when no candidate improves expected cost and objective is not explicitly service-focused.
  const bestSavingsCandidate = sortedEligible.reduce((a, b) => (b.meanTotalCostSavings > a.meanTotalCostSavings ? b : a), fcfs);
  const noImprovement = bestSavingsCandidate.meanTotalCostSavings <= 1e-12;
  const chosen = top;
  const tiedWith = markTies(sortedEligible, chosen, TIE_EPSILON_BENCHMARK);

  const allAlternatives: BenchmarkCandidate[] = [...sortedEligible, ...ineligible];
  const alternatives: RecommendationAlternative[] = allAlternatives.map((c) => ({
    algorithm: c.algorithm,
    label: c.label,
    rank: c.rank,
    eligible: c.eligible,
    score: c.weightedScore,
    tieWithTop: c.tieWithTop,
    summary: `${c.eligible ? 'Eligible' : 'Ineligible: service-quality guardrail'} · mean savings ${formatMoney(c.meanTotalCostSavings, currency, 4)} ± ${formatMoney(c.savingsStd, currency, 4)} across ${c.seedsTotal} seed(s); ${c.seedsImproved}/${c.seedsTotal} seeds improved; score ${c.weightedScore.toFixed(3)}.`,
    tradeoffs: c.tradeoffs,
    benchmark: c,
  }));

  const seeds = benchmark.seeds;
  const selectedStats = benchmark.algorithms.find(a => a.algorithm === chosen.algorithm)?.pairedStatistics;
  const cost = selectedStats?.costSavings;
  // The score and the winner were both estimated on these seeds. A cost
  // interval does not estimate the probability that the ranking generalises.
  const confidence = 'low';
  const confidenceReason = `Retrospective ranking on ${seeds.length} seed(s) with no independent confirmation. ` +
    (cost && cost.std !== null && cost.std > 0
      ? `Exploratory 95% interval for raw FCFS minus selected spend is [${formatMoney(cost.ci95Lower, currency, 4)}, ${formatMoney(cost.ci95Upper, currency, 4)}].`
      : 'Insufficient variation or pairs to infer cost uncertainty.');

  const reasons: string[] = [];
  reasons.push(`Weighted score ${chosen.weightedScore.toFixed(3)}. Relative to FCFS, completion changed by ${((chosen.meanCompletionRate - baseCompletion) * 100).toFixed(2)} pp and on-time service by ${((chosen.meanDeadlineCompliance - baseDeadline) * 100).toFixed(2)} pp. Matched service on ${selectedStats?.comparableSavings?.n ?? 0}/${seeds.length} seeds.`);
  if (chosen.algorithm === 'multi-objective') reasons.push('This comparator selects parameters after each full simulation. Its results include hindsight.');
  reasons.push(`Retrospective benchmark selection over ${seeds.length} seed(s) (mean ± sample std, never best-seed picking) for objective "${objective.label}".`);
  reasons.push(`Service-quality guardrail: completion and on-time rates may not fall more than ${(objective.constraintTolerance * 100).toFixed(1)} pp below FCFS. ${eligible.length} of ${candidates.length} candidates eligible.`);
  reasons.push(
    `${chosen.label}: mean estimated savings ${formatMoney(chosen.meanTotalCostSavings, currency, 4)} (${chosen.meanRelativeSavings === null ? 'N/A' : `${(chosen.meanRelativeSavings * 100).toFixed(2)}%`}), seeds improved ${chosen.seedsImproved}/${chosen.seedsTotal}, completion ${formatPercent(chosen.meanCompletionRate)}, on-time ${formatPercent(chosen.meanDeadlineCompliance)}, unused prepaid ${formatTokens(chosen.meanUnusedPrepaid)} tokens.`,
  );
  if (chosen.negativeSavings) {
    reasons.push(`WARNING: the selected candidate has NEGATIVE mean savings (${formatMoney(chosen.meanTotalCostSavings, currency, 4)}): it spends more on overflow than FCFS in exchange for the objective's service-quality or capacity criteria.`);
  }
  if (noImprovement) {
    reasons.push('No eligible candidate spent less than FCFS on average. A service-focused objective may still select a higher-cost policy.');
  }
  if (tiedWith.length > 0) {
    reasons.push(`Score tie within ${TIE_EPSILON_BENCHMARK.toFixed(3)} points: ${[chosen.algorithm, ...tiedWith].map((a) => algorithmInfo(a).label).join(', ')}. Ranking uses unrounded score, then raw savings and then policy order.`);
  }
  for (const c of ineligible) {
    reasons.push(`Excluded ${c.label}: ${c.eligibilityIssues.join(' ')}`);
  }

  const tradeoffs: string[] = [...chosen.tradeoffs];
  if (chosen.savingsStd !== null && chosen.savingsStd > 1e-12) {
    tradeoffs.push(`Seed dispersion: savings range ${formatMoney(chosen.savingsMin, currency, 4)} to ${formatMoney(chosen.savingsMax, currency, 4)} (std ${formatMoney(chosen.savingsStd, currency, 4)}).`);
  }
  for (const c of [bestSavingsCandidate]) {
    if (c.meanTotalCostSavings > chosen.meanTotalCostSavings + 1e-12) {
      tradeoffs.push(`${c.label} has higher mean savings (${formatMoney(c.meanTotalCostSavings, currency, 4)}) but a lower weighted score for "${objective.label}".`);
    }
  }

  return {
    app: 'TokenFlux',
    appVersion: APP_VERSION,
    engineVersion: ENGINE_VERSION,
    mode: 'retrospective-benchmark',
    modeLabel: 'Retrospective benchmark selection (same-scenario evidence)',
    retrospective: true,
    objective: objective.id,
    objectiveLabel: objective.label,
    objectiveDescription: objective.description,
    recommendedAlgorithm: chosen.algorithm,
    recommendedLabel: chosen.label,
    confidence,
    confidenceReason,
    isTie: tiedWith.length > 0,
    tiedWith,
    noImprovement,
    negativeSavingsFlag: chosen.negativeSavings,
    criteriaWeights: weights,
    criteria: RECOMMENDATION_CRITERIA.map((c) => ({ ...c, weight: weights[c.key] })),
    features,
    featureList: describeFeatures(features),
    alternatives,
    reasons,
    tradeoffs,
    constraints: [
      `Mean completion rate must be at least FCFS − ${(objective.constraintTolerance * 100).toFixed(1)} pp (actual guardrail used: ${(objective.constraintTolerance * 100).toFixed(1)} pp).`,
      `Mean on-time completion must be at least FCFS − ${(objective.constraintTolerance * 100).toFixed(1)} pp.`,
      'For the minimise-expenditure objective, FCFS is kept when no candidate has positive mean savings.',
      `Criterion scores are min–max normalised across the ${ALGORITHMS.length} candidates on the same benchmark; ties are preserved and reported.`,
      'Spend differences may reflect fewer completed tasks. Compare service counts even when the guardrail is met.',
    ],
    limitations: [
      'Retrospective selection is measured on the existing synthetic seeded workload(s) only; it is not a guarantee for future traffic or other scenarios.',
      `The selected policy is chosen from ${ALGORITHMS.length} heuristic algorithms; the true optimum is unknown.`,
      'Savings are illustrative modelled expenditure, not realised cash.',
      'Benchmark must match the current configuration exactly; otherwise the recommendation falls back to the explainable heuristic and says so.',
      'Compute scoring uses the deterministic candidate-count overhead. Machine-dependent timings are reported separately. Raw spend differences may reflect fewer completions.',
    ],
    heuristicRules: HEURISTIC_RULES,
    benchmarkSeeds: seeds,
    benchmarkApplied: true,
    benchmarkInapplicableReasons: [],
    inputs: { tolerance: objective.constraintTolerance, tieEpsilon: TIE_EPSILON_BENCHMARK, heuristicMinImprovement: HEURISTIC_MIN_IMPROVEMENT },
  };
}

function benchmarkTradeoffs(id: AlgorithmId, meanSavings: number, completion: number, deadline: number, currency: string, seedsImproved: number, seedsTotal: number): string[] {
  const lines: string[] = [];
  if (!seedsTotal) lines.push('No benchmark data.');
  lines.push(`Mean completion ${formatPercent(completion)}; mean on-time ${formatPercent(deadline)}.`);
  lines.push(`Seeds improved ${seedsImproved}/${seedsTotal}.`);
  if (meanSavings < -1e-12) lines.push(`Negative mean savings (${formatMoney(meanSavings, currency, 4)}). Spends more on overflow than FCFS.`);
  else if (Math.abs(meanSavings) <= 1e-12) lines.push('Mean savings are zero: outcome ties the FCFS baseline on estimated cost.');
  switch (id) {
    case 'fcfs':
      lines.push('Baseline reference: any candidate is compared against it on identical inputs.');
      break;
    case 'edf':
      lines.push('Deadline-first may ignore priority and capacity shape.');
      break;
    case 'priority-greedy':
      lines.push('Priority-first can spend overflow early for urgent work.');
      break;
    case 'best-fit':
      lines.push('Capacity-aware ordering relies on the known bucket capacity profile.');
      break;
    case 'multi-objective':
      lines.push('Evaluates six candidate parameter sets, so compute time is higher.');
      break;
    case 'pcads':
      lines.push('Proactive deferral is bounded and relies on known future prepaid capacity contracts, not future arrivals or outcomes.');
      break;
  }
  return lines;
}

/**
 * Build an adaptive algorithm recommendation. Uses retrospective benchmark evidence
 * only when a matching benchmark is supplied and applicable; otherwise returns the
 * clearly labelled explainable heuristic.
 */
export function buildRecommendation(input: {
  scenario: Scenario;
  objective: RecommendationObjective;
  benchmark?: BenchmarkOutput | null;
  tasksImported?: boolean;
  weights?: ObjectiveWeights;
}): RecommendationResult {
  const objective = objectivePreset(input.objective);
  const features = extractWorkloadFeatures(input.scenario);
  const applicability = input.benchmark
    ? benchmarkApplicability(input.benchmark, input.scenario, input.tasksImported === true)
    : { applicable: false, reasons: ['No benchmark has been run for this experiment yet.'] };
  if (input.weights && input.benchmark && Object.keys(input.weights).some((k) =>
    input.weights![k as keyof ObjectiveWeights] !== input.benchmark!.weights[k as keyof ObjectiveWeights])) {
    applicability.reasons.push('Benchmark scheduler weights differ from the current experiment.');
    applicability.applicable = false;
  }
  if (input.benchmark && applicability.applicable) {
    return buildBenchmarkRecommendation(input.benchmark, features, objective, input.scenario);
  }
  return buildHeuristicRecommendation(features, objective, input.scenario, applicability.reasons);
}

/** Human-readable plain-text summary for export/reports. */
export function recommendationToText(r: RecommendationResult): string {
  const lines: string[] = [];
  lines.push(`TokenFlux ${APP_VERSION} — Adaptive algorithm recommendation`);
  lines.push(`Engine: ${r.engineVersion}`);
  lines.push(`Mode: ${r.modeLabel}`);
  lines.push(`Objective: ${r.objectiveLabel} — ${r.objectiveDescription}`);
  lines.push(`Recommended: ${r.recommendedLabel} (${r.recommendedAlgorithm})${r.isTie ? ` — TIE with ${r.tiedWith.join(', ')}` : ''}`);
  lines.push(`Confidence: ${r.confidence} — ${r.confidenceReason}`);
  lines.push('');
  lines.push('Criterion weights:');
  for (const c of r.criteria) lines.push(`- ${c.label}: ${(c.weight * 100).toFixed(0)}% — ${c.description}`);
  lines.push('');
  lines.push('Workload features:');
  for (const f of r.featureList) lines.push(`- ${f.label}: ${f.display} — ${f.meaning}`);
  lines.push('');
  lines.push('Ranked alternatives:');
  for (const a of r.alternatives) {
    lines.push(`- #${a.rank} ${a.label} (${a.algorithm}) — ${a.eligible ? 'eligible' : 'INELIGIBLE'} — ${a.score === null ? 'no score' : a.score.toFixed(3)}${a.tieWithTop ? ' [tied with top]' : ''}`);
    lines.push(`    ${a.summary}`);
    for (const t of a.tradeoffs) lines.push(`    · ${t}`);
  }
  lines.push('');
  lines.push('Reasons:');
  for (const s of r.reasons) lines.push(`- ${s}`);
  lines.push('');
  lines.push('Trade-offs:');
  for (const s of r.tradeoffs) lines.push(`- ${s}`);
  lines.push('');
  lines.push('Constraints & guardrails:');
  for (const s of r.constraints) lines.push(`- ${s}`);
  lines.push('');
  lines.push('Limitations:');
  for (const s of r.limitations) lines.push(`- ${s}`);
  lines.push('');
  lines.push('Developed by Pratham Patil · AI-assisted prototype');
  return lines.join('\n');
}

/** Metric helper used by UI badges: recommended savings label for retrospective mode. */
export function recommendationSavingsSummary(r: RecommendationResult, currency = 'USD'): string {
  const alt = r.alternatives.find((a) => a.algorithm === r.recommendedAlgorithm);
  if (!alt?.benchmark) return 'Not measured in heuristic mode — run a benchmark for measured savings.';
  const b = alt.benchmark;
  const sign = b.meanTotalCostSavings > 0 ? '' : b.meanTotalCostSavings < 0 ? 'negative ' : '';
  return `${sign}${formatMoney(b.meanTotalCostSavings, currency, 4)} mean raw spend reduction ± ${formatMoney(b.savingsStd, currency, 4)} std (${b.seedsImproved}/${b.seedsTotal} seeds improved)`;
}

/** Utility exposed for tests: the objective weights to pass to runAlgorithm. */
export function schedulerWeightsForObjective(objective: RecommendationObjective): ObjectiveWeights {
  return { ...objectivePreset(objective).schedulerWeights };
}

// Re-export for dashboards that show feature metrics alongside Schedule/Metrics types.
export type { Metrics };
