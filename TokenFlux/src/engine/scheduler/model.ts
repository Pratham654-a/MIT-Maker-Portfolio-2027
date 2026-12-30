import type { Task, WorkloadConfig } from '../workload';
import { clamp, roundTo } from '../rng';

export type AlgorithmId = 'fcfs' | 'edf' | 'priority-greedy' | 'best-fit' | 'multi-objective' | 'pcads';

export interface AlgorithmInfo {
  id: AlgorithmId;
  label: string;
  short: string;
  description: string;
  complexity: string;
  assumptions: string;
}

export const ALGORITHMS: AlgorithmInfo[] = [
  {
    id: 'fcfs',
    label: 'FCFS Baseline',
    short: 'FCFS',
    description:
      'First-Come First-Served: processes arrived tasks in arrival order. Overflow is only used when a task reaches its deadline bucket, so flexible work can crowd out urgent work.',
    complexity: 'O(P · N log N) for P buckets and N tasks (sorting each bucket).',
    assumptions: 'Tasks may be split across buckets. Prepaid capacity expires at the end of each bucket.',
  },
  {
    id: 'edf',
    label: 'Earliest Deadline First',
    short: 'EDF',
    description:
      'Always runs the arrived task with the nearest deadline first, using prepaid capacity and overflow only for tasks due now or overdue.',
    complexity: 'O(P · N log N). Optimal for preemptive single-resource feasibility without overflow costs, but not for overflow cost minimisation.',
    assumptions: 'Deadline-only ordering ignores task priority and capacity shape.',
  },
  {
    id: 'priority-greedy',
    label: 'Priority-Aware Greedy',
    short: 'Priority',
    description:
      'Orders tasks by priority (5 highest), then deadline, then arrival. Urgent tasks may use overflow one bucket before their deadline; other tasks only when due or overdue.',
    complexity: 'O(P · N log N). Greedy, no lookahead.',
    assumptions: 'Higher priority strictly dominates deadline urgency in ordering.',
  },
  {
    id: 'best-fit',
    label: 'Capacity-Aware Best-Fit',
    short: 'Best-Fit',
    description:
      'Due tasks first; then tasks whose remaining demand fits the current bucket are preferred, ordered by required token rate (remaining demand per remaining bucket), then deadline and priority.',
    complexity: 'O(P · N log N).',
    assumptions: 'Ranks ready tasks against the available capacity at the start of this bucket.',
  },
  {
    id: 'multi-objective',
    label: 'Multi-Objective + Local Search',
    short: 'Multi-Obj',
    description:
      'Scores tasks by objective weights (deadline risk, priority delay, completion) and may use overflow early for urgent tasks when the weighted deadline penalty exceeds the overflow weight. Retrospective search compares six full simulations including a retry-aware candidate. The winning configuration uses hindsight.',
    complexity: 'O(K · P · N log N) with K = 6 bounded candidate configurations; heuristic, not globally optimal.',
    assumptions: 'Objective normalisation is documented in ALGORITHMS.md; local search is over parameter candidates only.',
  },
  {
    id: 'pcads',
    label: 'Predictive Capacity-Aware Deferred Scheduling',
    short: 'PCADS',
    description:
      'PCADS uses only arrived tasks, known future prepaid capacity contracts and an explicit bounded deferral horizon. Flexible work may be proactively deferred (bounded per task) when forecast headroom covers ready work, expected retries and uncertain arrivals. Due work runs first. PCADS never reads future realised arrivals or future random outcomes.',
    complexity: 'O(P · N · (log N + H)) with bounded deferral horizon H (default 4 buckets). Heuristic only; no optimality claim.',
    assumptions:
      'Scoring weights derive from the user objective weights (and optional caller overrides). Known future bucket capacities are contracts, not forecasts of demand. No future arrivals or hidden failure outcomes are inspected.',
  },
];

/** Policy decision record suitable for explanation UIs and traces. */
export interface PolicyDecision {
  period: number;
  taskId: string;
  action: 'execute' | 'defer' | 'overflow' | 'rescue' | 'complete' | 'fail' | 'validate-reject' | 'retry';
  reason: string;
  alternative?: string;
  prepaidTokens?: number;
  overflowTokens?: number;
  deferUntil?: number;
  attempt?: number;
}

/**
 * PCADS scoring weights. All components are normalised to [0, 1] before weighting.
 * The defaults are derived from the user's objective weights via
 * `pcadsWeightsFromObjective`; callers may override them explicitly.
 */
export interface PcadsScoringWeights {
  overflowCost: number;
  deadlineRisk: number;
  waitingTime: number;
  futureContention: number;
  retryExposure: number;
  serviceQuality: number;
  /** Maximum number of buckets ahead PCADS may evaluate for a deferral candidate. */
  horizonBuckets: number;
  /** Maximum number of proactive deferrals per task (starvation guard). */
  maxDeferralsPerTask: number;
}

export const DEFAULT_PCADS_WEIGHTS: PcadsScoringWeights = {
  overflowCost: 1,
  deadlineRisk: 1.2,
  waitingTime: 0.8,
  futureContention: 0.6,
  retryExposure: 0.5,
  serviceQuality: 1,
  horizonBuckets: 4,
  maxDeferralsPerTask: 2,
};

export function pcadsWeightsFromObjective(w: ObjectiveWeights, override?: Partial<PcadsScoringWeights>): PcadsScoringWeights {
  const merged: Partial<PcadsScoringWeights> = {
    overflowCost: 0.5 + 0.5 * (w.overflowCost ?? 1),
    deadlineRisk: 0.5 + 0.5 * (w.deadlineViolations ?? 1.2),
    waitingTime: 0.5 * (w.priorityDelay ?? 0.8) + 0.2,
    futureContention: 0.5 + 0.5 * (w.unusedCapacity ?? 0.6),
    retryExposure: 0.5,
    serviceQuality: 0.5 + 0.5 * (w.completionRate ?? 1),
    ...(override ?? {}),
  };
  const pos = (v: unknown, d: number, max = 100): number => {
    const n = Number(v);
    return Number.isFinite(n) ? clamp(n, 0, max) : d;
  };
  const base = DEFAULT_PCADS_WEIGHTS;
  return {
    overflowCost: pos(merged.overflowCost, base.overflowCost),
    deadlineRisk: pos(merged.deadlineRisk, base.deadlineRisk),
    waitingTime: pos(merged.waitingTime, base.waitingTime),
    futureContention: pos(merged.futureContention, base.futureContention),
    retryExposure: pos(merged.retryExposure, base.retryExposure),
    serviceQuality: pos(merged.serviceQuality, base.serviceQuality),
    horizonBuckets: clamp(Math.round(pos(merged.horizonBuckets, base.horizonBuckets, 48)), 1, 48),
    maxDeferralsPerTask: clamp(Math.round(pos(merged.maxDeferralsPerTask, base.maxDeferralsPerTask, 10)), 0, 10),
  };
}

/**
 * Optional simulated output-validation retry mode. This is distinct from the
 * deterministic JSON validation engine: it is a reproducible synthetic roll.
 */
export interface ValidationSimulationOptions {
  /** Defaults to true whenever constructed; rate 0 means no simulated rejections. */
  enabled?: boolean;
  /** Synthetic probability that an execution-successful output fails validation (0-1). */
  failureRate?: number;
  /** Maximum validation retries after rejection. */
  retryLimit?: number;
  /** Base backoff in buckets (exponential, capped at 8). */
  retryBackoffBuckets?: number;
}

export function resolveValidationSimulation(
  config: { validationFailureRate?: number; validationRetryLimit?: number; validationRetryBackoff?: number },
  options?: ValidationSimulationOptions,
): { enabled: boolean; failureRate: number; retryLimit: number; retryBackoffBuckets: number } {
  const cfgRate = clamp(Number(config.validationFailureRate) || 0, 0, 1);
  const failureRate = clamp(Number(options?.failureRate ?? cfgRate) || 0, 0, 1);
  const enabled = options?.enabled ?? (failureRate > 0 || Number(config.validationFailureRate) > 0);
  return {
    enabled,
    failureRate,
    retryLimit: clamp(Math.round(Number(options?.retryLimit ?? config.validationRetryLimit ?? 1) || 0), 0, 10),
    retryBackoffBuckets: clamp(Math.round(Number(options?.retryBackoffBuckets ?? config.validationRetryBackoff ?? 1) || 0), 0, 8),
  };
}

export function algorithmInfo(id: AlgorithmId): AlgorithmInfo {
  return ALGORITHMS.find((a) => a.id === id) ?? (ALGORITHMS[0] as AlgorithmInfo);
}

export interface ObjectiveWeights {
  overflowCost: number;
  deadlineViolations: number;
  priorityDelay: number;
  unusedCapacity: number;
  completionRate: number;
  computationOverhead: number;
}

export const DEFAULT_OBJECTIVE_WEIGHTS: ObjectiveWeights = {
  overflowCost: 1,
  deadlineViolations: 1.2,
  priorityDelay: 0.8,
  unusedCapacity: 0.6,
  completionRate: 1,
  computationOverhead: 0.2,
};

export function sanitizeWeights(w: Partial<ObjectiveWeights> | undefined): ObjectiveWeights {
  const base = { ...DEFAULT_OBJECTIVE_WEIGHTS, ...(w ?? {}) };
  return {
    overflowCost: clamp(Number(base.overflowCost) || 0, 0, 100),
    deadlineViolations: clamp(Number(base.deadlineViolations) || 0, 0, 100),
    priorityDelay: clamp(Number(base.priorityDelay) || 0, 0, 100),
    unusedCapacity: clamp(Number(base.unusedCapacity) || 0, 0, 100),
    completionRate: clamp(Number(base.completionRate) || 0, 0, 100),
    computationOverhead: clamp(Number(base.computationOverhead) || 0, 0, 100),
  };
}

export type FailureEventType = 'capacity-reduction' | 'demand-spike' | 'temporary-failure' | 'resource-exhaustion';

export const FAILURE_EVENT_TYPES: { type: FailureEventType; label: string; hint: string }[] = [
  { type: 'capacity-reduction', label: 'Capacity reduction', hint: 'Removes a fraction of available prepaid capacity during the window.' },
  { type: 'demand-spike', label: 'Demand spike', hint: 'Scales token demand of tasks arriving during the window by (1 + magnitude).' },
  { type: 'temporary-failure', label: 'Temporary failure window', hint: 'Raises per-attempt failure probability during the window.' },
  { type: 'resource-exhaustion', label: 'Resource exhaustion', hint: 'Sets available prepaid capacity to zero during the window.' },
];

export interface FailureEvent {
  id: string;
  type: FailureEventType;
  startPeriod: number;
  endPeriod: number;
  /** Meaning depends on type: fraction (0-1) for reduction/failure, multiplier addition (0-3) for spike. */
  magnitude: number;
  label?: string;
}

export function sanitizeEvents(events: FailureEvent[] | undefined, periods: number): FailureEvent[] {
  if (!events) return [];
  const P = Math.max(1, Math.round(periods));
  return events
    .filter((e) => e && typeof e.type === 'string')
    .map((e, i) => {
      const a = Math.round(Number(e.startPeriod) || 0);
      const b = Number.isFinite(e.endPeriod) ? Math.round(e.endPeriod) : a;
      const lo = clamp(Math.min(a, b), 0, P - 1);
      const hi = clamp(Math.max(a, b), 0, P - 1);
      const maxMag = e.type === 'demand-spike' ? 3 : 1;
      return {
        id: typeof e.id === 'string' && e.id ? e.id : `event-${i + 1}`,
        type: e.type,
        startPeriod: lo,
        endPeriod: hi,
        magnitude: clamp(Number(e.magnitude) || 0, 0, maxMag),
        label: typeof e.label === 'string' ? e.label.slice(0, 80) : undefined,
      };
    });
}

export interface SimBucket {
  period: number;
  label: string;
  startHour: number;
  endHour: number;
  /** Prepaid share allocated to this bucket before failure-event reductions. */
  baseCapacity: number;
  reserved: number;
  baseAvailable: number;
  /** Effective prepaid capacity available to the scheduler after reductions. */
  available: number;
  reductionFraction: number;
  exhausted: boolean;
}

export interface Scenario {
  config: WorkloadConfig;
  buckets: SimBucket[];
  /** Tasks after deterministic demand-spike adjustments. */
  tasks: Task[];
  events: FailureEvent[];
  totalDemandTokens: number;
  totalAvailable: number;
  totalReserved: number;
  totalBaseCapacity: number;
  spikeAdjustedTaskCount: number;
}

function periodLabel(hoursPerBucket: number, startHour: number): string {
  const totalMinutes = Math.round(startHour * 60);
  const h = Math.floor(totalMinutes / 60) % 24;
  const m = totalMinutes % 60;
  const hh = String(h).padStart(2, '0');
  const mm = String(m).padStart(2, '0');
  const suffix = hoursPerBucket >= 24 ? 'd' : '';
  return suffix ? `Day ${Math.floor(startHour / 24) + 1}` : `${hh}:${mm}`;
}

/**
 * Prepare a scenario shared by every algorithm: identical tasks, identical bucket
 * capacities and identical failure conditions. Deterministic for a given config,
 * task list and event list.
 */
export function prepareScenario(
  config: WorkloadConfig,
  baseCapacity: { period: number; capacity: number; reserved: number; prepaidAvailable: number }[],
  tasks: Task[],
  events: FailureEvent[] = [],
): Scenario {
  const cleanEvents = sanitizeEvents(events, config.periods);
  const P = config.periods;

  const buckets: SimBucket[] = [];
  for (let t = 0; t < P; t++) {
    const base = baseCapacity[t] ?? { period: t, capacity: 0, reserved: 0, prepaidAvailable: 0 };
    let remainingFraction = 1;
    let exhausted = false;
    for (const ev of cleanEvents) {
      if (t < ev.startPeriod || t > ev.endPeriod) continue;
      if (ev.type === 'capacity-reduction') remainingFraction *= 1 - ev.magnitude;
      if (ev.type === 'resource-exhaustion') exhausted = true;
    }
    const reductionFraction = clamp(1 - remainingFraction, 0, 1);
    const available = exhausted ? 0 : Math.max(0, Math.round(base.prepaidAvailable * remainingFraction));
    buckets.push({
      period: t,
      label: periodLabel(config.bucketHours, t * config.bucketHours),
      startHour: t * config.bucketHours,
      endHour: (t + 1) * config.bucketHours,
      baseCapacity: base.capacity,
      reserved: base.reserved,
      baseAvailable: base.prepaidAvailable,
      available,
      reductionFraction: exhausted ? 1 : reductionFraction,
      exhausted,
    });
  }

  // Apply demand spikes deterministically to task copies.
  const spikeMultiplier = new Array<number>(P).fill(1);
  for (const ev of cleanEvents) {
    if (ev.type !== 'demand-spike') continue;
    for (let t = ev.startPeriod; t <= ev.endPeriod; t++) spikeMultiplier[t] = (spikeMultiplier[t] ?? 1) * (1 + ev.magnitude);
  }
  let spikeAdjustedTaskCount = 0;
  let totalDemandTokens = 0;
  const adjustedTasks: Task[] = tasks.map((task) => {
    const mult = spikeMultiplier[task.arrivalTime] ?? 1;
    if (mult === 1) {
      totalDemandTokens += task.tokens;
      return { ...task, status: 'pending', retryCount: 0 };
    }
    spikeAdjustedTaskCount++;
    const tokens = Math.max(1, Math.round(task.tokens * mult));
    totalDemandTokens += tokens;
    return { ...task, tokens, status: 'pending', retryCount: 0 };
  });

  return {
    config,
    buckets,
    tasks: adjustedTasks,
    events: cleanEvents,
    totalDemandTokens,
    totalAvailable: buckets.reduce((a, b) => a + b.available, 0),
    totalReserved: buckets.reduce((a, b) => a + b.reserved, 0),
    totalBaseCapacity: buckets.reduce((a, b) => a + b.baseCapacity, 0),
    spikeAdjustedTaskCount,
  };
}

/** Failure probability for a task attempt completing in `period`, including temporary failure windows. */
export function effectiveFailureProbability(scenario: Scenario, task: Task, period: number): number {
  let p = clamp(task.failureProbability, 0, 1);
  for (const ev of scenario.events) {
    if (ev.type !== 'temporary-failure') continue;
    if (period < ev.startPeriod || period > ev.endPeriod) continue;
    p = 1 - (1 - p) * (1 - clamp(ev.magnitude, 0, 1));
  }
  return clamp(p, 0, 1);
}

export function priorityFactor(priority: number): number {
  return 1 + 0.35 * (Math.max(1, Math.min(5, priority)) - 1);
}

// ---------------------------------------------------------------------------
// Result types
// ---------------------------------------------------------------------------

export interface ScheduleEntry {
  period: number;
  taskId: string;
  tokens: number;
  prepaidTokens: number;
  overflowTokens: number;
  priority: number;
  partial: boolean;
  attempt: number;
  /** True when the allocation came from the optional expiring-capacity rescue pass. */
  rescue?: boolean;
}

export interface BucketResult {
  period: number;
  label: string;
  startHour: number;
  endHour: number;
  baseCapacity: number;
  capacity: number;
  reserved: number;
  baseAvailable: number;
  prepaidAvailable: number;
  incomingDemand: number;
  scheduledTokens: number;
  prepaidUsed: number;
  overflowTokens: number;
  unusedPrepaid: number;
  overflowCost: number;
  completedTasks: number;
  failedAttempts: number;
  pendingEnd: number;
  reductionFraction: number;
  exhausted: boolean;
  cumulativePrepaidUsed: number;
  cumulativeOverflowTokens: number;
  cumulativeOverflowCost: number;
}

export type TaskOutcomeStatus = 'completed' | 'failed' | 'deferred';

export interface TaskOutcome {
  id: string;
  index: number;
  arrivalTime: number;
  deadline: number;
  priority: number;
  flexible: boolean;
  category: string;
  tokens: number;
  status: TaskOutcomeStatus;
  completedAt: number | null;
  onTime: boolean;
  failedAttempts: number;
  /** Simulated validation rejections (always 0 when validation simulation is off). */
  validationFailures: number;
  /** True when execution completed at least once, even if validation later rejected it. */
  executionCompleted: boolean;
  /** True when the output was accepted by the simulated validation step (or execution completed with validation simulation off). */
  validated: boolean;
  /** True when validation retries were exhausted and the output was finally rejected. */
  rejected: boolean;
  consumedTokens: number;
  retryTokens: number;
  /** Demand still eligible for execution, including a pending retry. */
  remainingTokens: number;
  waitingBuckets: number | null;
  firstExecutionPeriod: number | null;
}

export interface Metrics {
  taskCount: number;
  totalDemandTokens: number;
  consumedTokens: number;
  prepaidUsed: number;
  overflowTokens: number;
  unusedPrepaid: number;
  totalPrepaidAvailable: number;
  prepaidFixedCost: number;
  overflowPricePerMillion: number;
  overflowCost: number;
  totalEstimatedCost: number;
  capacityUtilization: number;
  completionRate: number;
  completedTasks: number;
  onTimeCompleted: number;
  deadlineViolations: number;
  deadlineCompliance: number;
  meanWaitingBuckets: number | null;
  meanWaitingHours: number | null;
  meanPriorityWeightedDelay: number;
  retryTokens: number;
  retryOverheadRatio: number;
  totalFailures: number;
  failedTasksEver: number;
  recoveredTasks: number;
  permanentlyFailedTasks: number;
  deferredTasks: number;
  failureRecoveryRate: number | null;
  failureAdditionalOverflowCost: number;
  peakOverflowTokens: number;
  peakUnusedPrepaid: number;
  computeTimeMs: number;
  /** True when simulated output-validation retries were active for this run. */
  validationMode?: boolean;
  /** Synthetic validation rejection probability used by this run (0 when validation simulation is off). */
  validationFailureRate?: number;
  /** Total simulated validation rejection events across all attempts (including later accepted outputs). */
  validationRejectionEvents?: number;
  /** Tasks whose execution phase completed at least once (including outputs later rejected). */
  executionCompletedTasks?: number;
  /** Outputs accepted by simulated validation (equals completedTasks; all completed outputs when validation is off). */
  validatedOutputs?: number;
  /** Outputs rejected after exhausting simulated validation retries. */
  rejectedOutputs?: number;
  /** Tasks still unresolved at the horizon end (deferred, never validated). */
  unresolvedOutputs?: number;
  /** Completed on first attempt with no execution failure and no validation rejection. */
  firstAttemptAccepted?: number;
  firstAttemptAcceptanceRate?: number | null;
  finalAcceptanceRate?: number | null;
  /** Accepted outputs completed on or before their deadline divided by all tasks. */
  deadlineAdjustedAcceptedRate?: number | null;
  /** Overflow attributed to failed/rejected attempts, including terminal failures. */
  retryExpenditure?: number;
  /** Actual overflow on attempts after the first. Overlaps other cost attributions. */
  repeatAttemptExpenditure?: number;
  repeatAttemptOverflowTokens?: number;
  validationRejectedOverflowTokens?: number;
  /** Modelled overflow expenditure on attempts whose simulated validation rejected the output. */
  rejectedOutputExpenditure?: number;
  /** Tokens consumed on attempts that produced an accepted output. */
  usefulValidatedTokens?: number;
  /** Total estimated cost divided by completed tasks (null when zero completed tasks). */
  costPerCompletedTask?: number | null;
  /** Total estimated cost divided by validated outputs (null when zero validated outputs). */
  costPerValidatedOutput?: number | null;
}

export interface ObjectiveComponents {
  overflowCost: number;
  deadlineViolations: number;
  priorityDelay: number;
  unusedCapacity: number;
  completionGap: number;
  computationOverhead: number;
}

export interface ObjectiveBreakdown {
  components: ObjectiveComponents;
  weighted: ObjectiveComponents;
  weights: ObjectiveWeights;
  total: number;
  explanation: string[];
}

export interface AlgorithmMeta {
  candidatesEvaluated: number;
  bestCandidateIndex: number;
  localSearchImprovement: number;
  notes: string[];
}

export interface RescueSummary {
  enabled: boolean;
  tokens: number;
  tasksMoved: number;
  byPeriod: number[];
  entries: { period: number; taskId: string; tokens: number; deadline: number; priority: number }[];
}

export interface AlgorithmResult {
  algorithm: AlgorithmId;
  label: string;
  metrics: Metrics;
  buckets: BucketResult[];
  objective: ObjectiveBreakdown;
  meta: AlgorithmMeta;
  schedule?: ScheduleEntry[];
  taskOutcomes?: TaskOutcome[];
  /** Present when the additive expiring-capacity rescue pass was enabled for this run. */
  rescue?: RescueSummary;
  /** Bounded policy decision records (currently emitted by PCADS; capped for memory safety). */
  decisions?: PolicyDecision[];
}

/**
 * Normalised objective (lower is better). Components are dimensionless with overflow capped at 5 and others at 1
 * (computationOverhead uses a deterministic effort proxy, not wall-clock time).
 */
export function computeObjective(
  scenario: Scenario,
  metrics: Metrics,
  weightsInput: ObjectiveWeights,
  candidatesEvaluated = 1,
  totalCandidates = 1,
  legacyV2 = false,
): ObjectiveBreakdown {
  const weights = sanitizeWeights(weightsInput);
  const pricePerToken = scenario.config.overflowPricePerMillion / 1_000_000;
  const capacityValue = scenario.totalAvailable * pricePerToken;
  // With no prepaid pool, use one workload of overflow as the reference.
  const referenceCost = capacityValue || (legacyV2 ? 0 : scenario.totalDemandTokens * pricePerToken);
  const overflowNorm = referenceCost > 0 ? clamp(metrics.overflowCost / referenceCost, 0, 5) : 0;
  const deadlineNorm = metrics.taskCount > 0 ? clamp(metrics.deadlineViolations / metrics.taskCount, 0, 1) : 0;
  const priorityDelayNorm =
    metrics.taskCount > 0 ? clamp(metrics.meanPriorityWeightedDelay / (Math.max(1, scenario.config.periods) * 2.4), 0, 1) : 0;
  const unusedNorm = scenario.totalAvailable > 0 ? clamp(metrics.unusedPrepaid / scenario.totalAvailable, 0, 1) : 0;
  const completionGap = clamp(1 - metrics.completionRate, 0, 1);
  const overheadNorm = totalCandidates > 1 ? clamp((candidatesEvaluated - 1) / (totalCandidates - 1), 0, 1) : 0;

  const components: ObjectiveComponents = {
    overflowCost: overflowNorm,
    deadlineViolations: deadlineNorm,
    priorityDelay: priorityDelayNorm,
    unusedCapacity: unusedNorm,
    completionGap,
    computationOverhead: overheadNorm,
  };
  const weighted: ObjectiveComponents = {
    overflowCost: weights.overflowCost * overflowNorm,
    deadlineViolations: weights.deadlineViolations * deadlineNorm,
    priorityDelay: weights.priorityDelay * priorityDelayNorm,
    unusedCapacity: weights.unusedCapacity * unusedNorm,
    completionGap: weights.completionRate * completionGap,
    computationOverhead: weights.computationOverhead * overheadNorm,
  };
  const weightSum =
    weights.overflowCost + weights.deadlineViolations + weights.priorityDelay + weights.unusedCapacity + weights.completionRate + weights.computationOverhead;
  const total = weightSum > 0 ? Object.values(weighted).reduce((a, b) => a + b, 0) / weightSum : 0;
  return {
    components,
    weighted,
    weights,
    total: legacyV2 ? roundTo(total, 6) : total,
    explanation: [
      'overflowCost: overflow expenditure normalised by prepaid tokens at overflow rates, falling back to workload demand at zero capacity.',
      'deadlineViolations: tasks not completed on or before their deadline divided by total tasks.',
      'priorityDelay: priority-weighted mean waiting time divided by (periods × 2.4, the maximum priority factor).',
      'unusedCapacity: expired unused prepaid tokens divided by total effective prepaid capacity.',
      'completionGap: 1 − completion rate.',
      'computationOverhead: deterministic search-effort proxy (candidates evaluated), not measured time.',
      'Total is the weighted average of the components using the user-configured weights.',
    ],
  };
}
