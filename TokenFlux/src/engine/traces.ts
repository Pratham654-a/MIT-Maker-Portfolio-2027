import { formatTokens } from './finance';
import { algorithmInfo, type AlgorithmId, type AlgorithmResult, type PolicyDecision, type Scenario, type ScheduleEntry } from './scheduler/model';
import { toCsv } from './export';

export type TraceReasonCategory =
  | 'earlier-deadline'
  | 'higher-priority'
  | 'available-prepaid-capacity'
  | 'capacity-expiry-avoidance'
  | 'overflow-prevention'
  | 'insufficient-available-capacity'
  | 'deadline-protection'
  | 'failure-recovery'
  | 'no-feasible-alternative';

export const TRACE_REASON_LABELS: Record<TraceReasonCategory, string> = {
  'earlier-deadline': 'Earlier deadline',
  'higher-priority': 'Higher priority',
  'available-prepaid-capacity': 'Available prepaid capacity',
  'capacity-expiry-avoidance': 'Capacity expiry avoidance',
  'overflow-prevention': 'Overflow prevention',
  'insufficient-available-capacity': 'Insufficient available capacity',
  'deadline-protection': 'Deadline protection',
  'failure-recovery': 'Failure recovery',
  'no-feasible-alternative': 'No feasible alternative',
};

export const TRACE_REASON_ORDER: TraceReasonCategory[] = [
  'earlier-deadline',
  'higher-priority',
  'available-prepaid-capacity',
  'overflow-prevention',
  'capacity-expiry-avoidance',
  'deadline-protection',
  'failure-recovery',
  'insufficient-available-capacity',
  'no-feasible-alternative',
];

export const TRACE_OBSERVED_VS_INFERRED_NOTE =
  'Observed facts come from the recorded schedule entries, bucket totals and task outcomes of the simulated run. Reason categories such as earlier deadline or higher priority are inferred from the order in which tasks were served within a bucket; they describe the ordering the policy produced, not a claim about internal policy code paths.';

export interface TraceCounterfactual {
  valid: true;
  baselineAlgorithm: AlgorithmId;
  baselineStatus: string;
  baselineCompletedAt: number | null;
  baselineOnTime: boolean;
  baselineOverflowTokens: number;
  baselineOverflowCost: number;
  baselineCompletionShare: string;
  /** candidate attributed overflow cost − baseline attributed overflow cost (negative = candidate spends less). */
  attributedCostDifference: number;
  /** baselineCompletion − candidate completion in buckets when both completed (negative = candidate finished earlier). */
  completionTimeDifference: number | null;
  note: string;
}

export interface DecisionTrace {
  taskId: string;
  index: number;
  category: string;
  flexible: boolean;
  priority: number;
  tokens: number;
  /** Arrival bucket of the task. */
  originalTime: number;
  /** Completion bucket, or last bucket in which any token was processed; null when never executed. */
  newTime: number | null;
  deadline: number;
  status: 'completed' | 'failed' | 'deferred';
  onTime: boolean;
  completedAt: number | null;
  firstExecutionPeriod: number | null;
  scheduledPeriods: number[];
  attempts: number;
  failedAttempts: number;
  prepaidTokens: number;
  overflowTokens: number;
  rescueTokens: number;
  retryTokens: number;
  overflowCostAttributed: number;
  availableCapacityAtFirstDecision: number | null;
  bucketPrepaidUsedAtFirstDecision: number | null;
  bucketOverflowTokensAtFirstDecision: number | null;
  policy: AlgorithmId;
  policyLabel: string;
  reasons: TraceReasonCategory[];
  reasonText: string;
  bindingConstraints: string[];
  observed: string[];
  inferred: string[];
  /** Bounded policy-recorded decisions for this task (for example PCADS defer/execute/retry/validation decisions). */
  recordedDecisions: PolicyDecision[];
  costAttribution: {
    overflowTokens: number;
    overflowCost: number;
    prepaidTokens: number;
    note: string;
  };
  counterfactual: TraceCounterfactual | null;
}

export interface DecisionTraceSet {
  app: 'TokenFlux';
  algorithm: AlgorithmId;
  algorithmLabel: string;
  baselineAlgorithm: 'fcfs';
  totalTasks: number;
  includedTraces: number;
  maxTraces: number;
  maxEntriesPerTask: number;
  truncated: boolean;
  truncationNotice: string | null;
  traces: DecisionTrace[];
  reasonCounts: Record<TraceReasonCategory, number>;
  observedVsInferredNote: string;
  counterfactualNote: string;
}

export interface BuildDecisionTracesInput {
  scenario: Scenario;
  result: AlgorithmResult;
  /** Optional baseline result on the identical scenario. When present, per-task counterfactuals are valid. */
  baseline?: AlgorithmResult | null;
  /** Bounded memory: maximum number of task traces retained (default 2000). */
  maxTraces?: number;
  /** Bounded memory: maximum schedule entries examined per task (default 64). */
  maxEntriesPerTask?: number;
}

const DEFAULT_MAX_TRACES = 2000;
const DEFAULT_MAX_ENTRIES_PER_TASK = 64;

interface BucketOrderInfo {
  firstPosition: number;
  suffixMaxDeadline: number;
  suffixMinPriority: number;
}

/**
 * Build explainable scheduling traces from actual simulator outputs. Every number
 * is derived from the recorded schedule entries, bucket states and task outcomes.
 * Bounded: at most `maxTraces` task traces and `maxEntriesPerTask` entries per task
 * are examined, with an explicit truncation notice when a limit is hit.
 */
export function buildDecisionTraces(input: BuildDecisionTracesInput): DecisionTraceSet {
  const { scenario, result, baseline } = input;
  const maxTraces = Math.max(1, Math.floor(input.maxTraces ?? DEFAULT_MAX_TRACES));
  const maxEntriesPerTask = Math.max(1, Math.floor(input.maxEntriesPerTask ?? DEFAULT_MAX_ENTRIES_PER_TASK));
  const schedule = result.schedule ?? [];
  const outcomes = result.taskOutcomes ?? [];
  const pricePerToken = scenario.config.overflowPricePerMillion / 1_000_000;

  const entriesByTask = new Map<string, ScheduleEntry[]>();
  for (const e of schedule) {
    const list = entriesByTask.get(e.taskId);
    if (list) list.push(e);
    else entriesByTask.set(e.taskId, [e]);
  }

  // Ordering analysis needs task deadlines, so build the bucket info from a deadline map.
  const deadlines = new Map<string, number>();
  for (const o of outcomes) deadlines.set(o.id, o.deadline);
  for (const t of scenario.tasks) if (!deadlines.has(t.id)) deadlines.set(t.id, t.deadline);

  // Recompute bucket order info with real deadlines (ScheduleEntry does not carry deadline).
  const byBucket = new Map<number, { taskId: string; deadline: number; priority: number }[]>();
  const seenPerBucket = new Map<number, Set<string>>();
  for (const e of schedule) {
    let seen = seenPerBucket.get(e.period);
    if (!seen) {
      seen = new Set<string>();
      seenPerBucket.set(e.period, seen);
    }
    if (seen.has(e.taskId)) continue;
    seen.add(e.taskId);
    const list = byBucket.get(e.period) ?? [];
    list.push({ taskId: e.taskId, deadline: deadlines.get(e.taskId) ?? 0, priority: e.priority });
    byBucket.set(e.period, list);
  }
  const orderInfo = new Map<number, Map<string, BucketOrderInfo>>();
  for (const [period, list] of byBucket) {
    const n = list.length;
    const suffixMax = new Array<number>(n + 1).fill(-Infinity);
    const suffixMin = new Array<number>(n + 1).fill(Infinity);
    for (let i = n - 1; i >= 0; i--) {
      suffixMax[i] = Math.max(suffixMax[i + 1] ?? -Infinity, list[i]!.deadline);
      suffixMin[i] = Math.min(suffixMin[i + 1] ?? Infinity, list[i]!.priority);
    }
    const m = new Map<string, BucketOrderInfo>();
    for (let i = 0; i < n; i++) {
      m.set(list[i]!.taskId, {
        firstPosition: i,
        suffixMaxDeadline: suffixMax[i + 1] ?? -Infinity,
        suffixMinPriority: suffixMin[i + 1] ?? Infinity,
      });
    }
    orderInfo.set(period, m);
  }

  // Baseline per-task attribution (only when baseline details are available).
  const baselineEntriesByTask = new Map<string, { overflow: number }>();
  const baselineOutcomeById = new Map((baseline?.taskOutcomes ?? []).map((o) => [o.id, o]));
  if (baseline) {
    for (const e of baseline.schedule ?? []) {
      const cur = baselineEntriesByTask.get(e.taskId) ?? { overflow: 0 };
      cur.overflow += e.overflowTokens;
      baselineEntriesByTask.set(e.taskId, cur);
    }
  }

  const totalTasks = outcomes.length;
  const truncated = totalTasks > maxTraces;
  const reasonCounts = Object.fromEntries(TRACE_REASON_ORDER.map((c) => [c, 0])) as Record<TraceReasonCategory, number>;
  const traces: DecisionTrace[] = [];
  const info = algorithmInfo(result.algorithm);
  const decisionsByTask = new Map<string, PolicyDecision[]>();
  for (const d of result.decisions ?? []) {
    const list = decisionsByTask.get(d.taskId);
    if (list) list.push(d);
    else decisionsByTask.set(d.taskId, [d]);
  }

  const limit = Math.min(totalTasks, maxTraces);
  for (let i = 0; i < limit; i++) {
    const o = outcomes[i]!;
    const allEntries = entriesByTask.get(o.id) ?? [];
    const taskMeta = scenario.tasks[i];

    let prepaidTokens = 0;
    let overflowTokens = 0;
    let rescueTokens = 0;
    const scheduledPeriods: number[] = [];
    let firstEntry: ScheduleEntry | null = null;
    for (const e of allEntries) {
      prepaidTokens += e.prepaidTokens;
      overflowTokens += e.overflowTokens;
      if (e.rescue) rescueTokens += e.tokens;
      if (!scheduledPeriods.includes(e.period)) scheduledPeriods.push(e.period);
      if (!firstEntry) firstEntry = e;
    }
    const firstPeriod = allEntries.length > 0 ? Math.min(...allEntries.map((e) => e.period)) : null;
    const lastPeriod = allEntries.length > 0 ? Math.max(...allEntries.map((e) => e.period)) : null;
    const newTime = o.completedAt !== null ? o.completedAt : lastPeriod;
    const overflowCostAttributed = overflowTokens * pricePerToken;

    const firstBucket = firstPeriod !== null ? result.buckets[firstPeriod] : undefined;

    const reasons = new Set<TraceReasonCategory>();
    const observed: string[] = [];
    const inferred: string[] = [];
    const bindingConstraints: string[] = [];

    observed.push(`Arrived in bucket ${o.arrivalTime}; deadline bucket ${o.deadline}; ${o.tokens} tokens; priority ${o.priority}; ${o.flexible ? 'flexible' : 'non-flexible'}.`);
    if (o.status === 'completed') {
      observed.push(
        `Completed in bucket ${o.completedAt} (${o.onTime ? 'on time' : 'after deadline'}), after ${o.failedAttempts} failed attempt(s), consuming ${formatTokens(o.consumedTokens)} tokens (${formatTokens(o.retryTokens)} retried).`,
      );
    } else if (o.status === 'failed') {
      observed.push(`Permanently failed after ${o.failedAttempts} failed attempt(s), consuming ${formatTokens(o.consumedTokens)} tokens.`);
    } else {
      observed.push(`Unfinished (deferred) at horizon end; consumed ${formatTokens(o.consumedTokens)} tokens; first execution ${o.firstExecutionPeriod === null ? 'never' : `bucket ${o.firstExecutionPeriod}`}.`);
    }
    if (prepaidTokens > 0) {
      observed.push(`Used ${formatTokens(prepaidTokens)} prepaid tokens across ${scheduledPeriods.length} bucket(s).`);
    }
    if (overflowTokens > 0) {
      observed.push(`Used ${formatTokens(overflowTokens)} overflow tokens (attributed cost ${overflowCostAttributed.toFixed(6)} ${scenario.config.currency}).`);
    }
    if (rescueTokens > 0) {
      observed.push(`Received ${formatTokens(rescueTokens)} tokens from the expiring-capacity rescue pass.`);
    }
    if (o.validationFailures > 0) {
      observed.push(
        o.rejected
          ? `Simulated validation rejected ${o.validationFailures} output attempt(s); validation retries were exhausted.`
          : `Simulated validation rejected ${o.validationFailures} output attempt(s). ${o.validated ? 'A later retry was accepted.' : 'No accepted retry within the horizon.'}`,
      );
      bindingConstraints.push(`Rejected outputs consumed ${formatTokens(o.validationFailures * o.tokens)} token(s).`);
    }
    const taskDecisions = (decisionsByTask.get(o.id) ?? []).slice(0, maxEntriesPerTask);
    if (taskDecisions.length > 0) {
      for (const d of taskDecisions) {
        if (d.action === 'defer') {
          observed.push(`Policy ${info.short} recorded a proactive deferral in bucket ${d.period}${d.deferUntil !== undefined ? ` until bucket ${d.deferUntil}` : ''}: ${d.reason}`);
        } else if (d.action === 'validate-reject') {
          observed.push(`Policy ${info.short} recorded a simulated validation rejection in bucket ${d.period}: ${d.reason}`);
        } else if (d.action === 'rescue') {
          observed.push(`Policy ${info.short} recorded a capacity-rescue allocation in bucket ${d.period}: ${d.reason}`);
        }
      }
    }
    const decisionsTruncated = (decisionsByTask.get(o.id)?.length ?? 0) > maxEntriesPerTask;

    if (prepaidTokens > 0) reasons.add('available-prepaid-capacity');
    if (rescueTokens > 0) reasons.add('capacity-expiry-avoidance');
    if (o.failedAttempts > 0 && o.status === 'completed') {
      reasons.add('failure-recovery');
      bindingConstraints.push(`Recovered after ${o.failedAttempts} failed attempt(s); retries re-consumed ${formatTokens(o.retryTokens)} tokens.`);
    }
    if (o.failedAttempts > 0 && o.status !== 'completed') {
      bindingConstraints.push(`Failed ${o.failedAttempts} attempt(s); retry limit / horizon prevented completion.`);
    }

    // Ordering-derived reasons per bucket in which this task was served.
    let beforeLaterDeadline = false;
    let beforeLowerPriority = false;
    let sawOverflowPressure = false;
    for (const period of scheduledPeriods) {
      const bucket = result.buckets[period];
      if (!bucket) continue;
      const infoMap = orderInfo.get(period);
      const taskPos = infoMap?.get(o.id);
      if (taskPos) {
        if (taskPos.suffixMaxDeadline > o.deadline) beforeLaterDeadline = true;
        if (taskPos.suffixMinPriority < o.priority) beforeLowerPriority = true;
      }
      if (bucket.overflowTokens > 0 && overflowTokens === 0 && prepaidTokens > 0) sawOverflowPressure = true;
    }
    if (beforeLaterDeadline) {
      reasons.add('earlier-deadline');
      inferred.push('Served before at least one task with a later deadline in the same bucket (inferred from service order).');
    }
    if (beforeLowerPriority) {
      reasons.add('higher-priority');
      inferred.push('Served before at least one lower-priority task in the same bucket (inferred from service order).');
    }
    if (sawOverflowPressure) {
      reasons.add('overflow-prevention');
      inferred.push('Allocated prepaid capacity only in a bucket where other work used overflow, avoiding overflow for this task.');
    }
    if (o.completedAt !== null && o.completedAt <= o.deadline) {
      const anyDeadlineBucket = scheduledPeriods.some((p) => p >= o.deadline - 1 && p <= o.deadline);
      if (anyDeadlineBucket) {
        reasons.add('deadline-protection');
        observed.push(`Processed in its deadline window (bucket ${o.deadline}${scheduledPeriods.includes(o.deadline - 1) ? ` or ${o.deadline - 1}` : ''}).`);
      }
    }
    if (o.status === 'deferred') {
      observed.push(`${formatTokens(o.remainingTokens)} tokens remain on the pending attempt at horizon end.`);
      if (o.failedAttempts + o.validationFailures === 0) {
        reasons.add('insufficient-available-capacity');
        inferred.push('Capacity and the policy’s overflow rule may have limited service before the horizon ended.');
      }
    }

    // Binding constraints.
    if (firstEntry && firstBucket) {
      bindingConstraints.push(
        `First allocation in bucket ${firstBucket.label}: prepaid available ${formatTokens(firstBucket.prepaidAvailable)}, bucket prepaid used ${formatTokens(firstBucket.prepaidUsed)}, bucket overflow ${formatTokens(firstBucket.overflowTokens)}, expiring unused ${formatTokens(firstBucket.unusedPrepaid)}.`,
      );
    }
    if (firstPeriod === null && o.status !== 'completed') {
      bindingConstraints.push('Never executed: no ready bucket before the deadline/horizon had capacity or overflow allowance for it.');
    }
    if (o.completedAt !== null && o.completedAt > o.deadline) {
      bindingConstraints.push(`Completed ${o.completedAt - o.deadline} bucket(s) after its deadline.`);
    }
    if (!o.flexible) bindingConstraints.push('Non-flexible work: cannot be deferred or moved by flexibility-aware policies.');
    if (o.priority >= 4) bindingConstraints.push('Urgent priority (4–5): competes for early and overflow capacity.');
    if (overflowTokens === 0 && prepaidTokens > 0 && o.status === 'completed') {
      bindingConstraints.push('All tokens for this task came from prepaid capacity (no overflow attributed).');
    }
    if (bindingConstraints.length === 0) bindingConstraints.push('No additional binding constraint identified from the recorded state.');
    if (decisionsTruncated) bindingConstraints.push('Decision list truncated. Token totals include every schedule entry.');

    const sortedReasons = TRACE_REASON_ORDER.filter((r) => reasons.has(r));
    for (const r of sortedReasons) reasonCounts[r] += 1;

    const reasonText =
      sortedReasons.length > 0
        ? sortedReasons.map((r) => TRACE_REASON_LABELS[r]).join(' · ')
        : 'No specific reason category matched the recorded state.';

    let counterfactual: TraceCounterfactual | null = null;
    if (baseline) {
      const bOutcome = baselineOutcomeById.get(o.id);
      const bOverflow = baselineEntriesByTask.get(o.id)?.overflow ?? 0;
      const bOverflowCost = bOverflow * pricePerToken;
      if (bOutcome) {
        const completionTimeDifference =
          bOutcome.completedAt !== null && o.completedAt !== null ? o.completedAt - bOutcome.completedAt : null;
        counterfactual = {
          valid: true,
          baselineAlgorithm: baseline.algorithm,
          baselineStatus: bOutcome.status,
          baselineCompletedAt: bOutcome.completedAt,
          baselineOnTime: bOutcome.onTime,
          baselineOverflowTokens: bOverflow,
          baselineOverflowCost: bOverflowCost,
          baselineCompletionShare:
            bOutcome.completedAt !== null || o.completedAt !== null
              ? `baseline ${bOutcome.completedAt ?? 'unfinished'} → candidate ${o.completedAt ?? 'unfinished'}`
              : 'both unfinished',
          attributedCostDifference: overflowCostAttributed - bOverflowCost,
          completionTimeDifference,
          note: 'Valid counterfactual: identical task, workload, capacity, seed, failures and price; only the scheduling policy differs. Attributed overflow cost only — the prepaid fixed fee is not allocated per task.',
        };
      }
    }

    traces.push({
      taskId: o.id,
      index: o.index,
      category: o.category,
      flexible: o.flexible,
      priority: o.priority,
      tokens: taskMeta?.tokens ?? o.tokens,
      originalTime: o.arrivalTime,
      newTime,
      deadline: o.deadline,
      status: o.status,
      onTime: o.onTime,
      completedAt: o.completedAt,
      firstExecutionPeriod: o.firstExecutionPeriod,
      scheduledPeriods,
      attempts: allEntries.reduce((max, entry) => Math.max(max, entry.attempt), 0),
      failedAttempts: o.failedAttempts,
      prepaidTokens,
      overflowTokens,
      rescueTokens,
      retryTokens: o.retryTokens,
      overflowCostAttributed,
      availableCapacityAtFirstDecision: firstBucket?.prepaidAvailable ?? null,
      bucketPrepaidUsedAtFirstDecision: firstBucket?.prepaidUsed ?? null,
      bucketOverflowTokensAtFirstDecision: firstBucket?.overflowTokens ?? null,
      policy: result.algorithm,
      policyLabel: info.label,
      reasons: sortedReasons,
      reasonText,
      bindingConstraints,
      observed,
      inferred,
      recordedDecisions: taskDecisions,
      costAttribution: {
        overflowTokens,
        overflowCost: overflowCostAttributed,
        prepaidTokens,
        note:
          'Overflow tokens are attributed at the configured overflow price per token. Prepaid tokens carry zero marginal attribution because the prepaid fee is a horizon-level fixed cost that is not allocated per task.',
      },
      counterfactual,
    });
  }

  const truncationNotice = truncated
    ? `Showing the first ${maxTraces} of ${totalTasks} task traces to keep memory bounded. Narrow the workload or raise the trace limit (bounded) to inspect more.`
    : null;

  return {
    app: 'TokenFlux',
    algorithm: result.algorithm,
    algorithmLabel: info.label,
    baselineAlgorithm: 'fcfs',
    totalTasks,
    includedTraces: traces.length,
    maxTraces,
    maxEntriesPerTask,
    truncated,
    truncationNotice,
    traces,
    reasonCounts,
    observedVsInferredNote: TRACE_OBSERVED_VS_INFERRED_NOTE,
    counterfactualNote: baseline
      ? 'Per-task counterfactuals compare the same task under FCFS and the candidate on identical inputs; only overflow cost is attributed per task.'
      : 'No baseline result was supplied, so no per-task savings or counterfactual claims are made.',
  };
}

export interface TraceFilter {
  reason?: TraceReasonCategory | 'all';
  priority?: number | 'all';
  status?: 'completed' | 'failed' | 'deferred' | 'all';
  search?: string;
  /** Inclusive bucket window; matches tasks served in the window, or never-executed tasks that arrived in it. */
  windowStart?: number | null;
  windowEnd?: number | null;
}

export function filterDecisionTraces(traces: DecisionTrace[], filter: TraceFilter): DecisionTrace[] {
  const q = (filter.search ?? '').trim().toLowerCase();
  const start = filter.windowStart ?? null;
  const end = filter.windowEnd ?? null;
  return traces.filter((t) => {
    if (filter.reason && filter.reason !== 'all' && !t.reasons.includes(filter.reason)) return false;
    if (filter.priority !== undefined && filter.priority !== 'all' && t.priority !== filter.priority) return false;
    if (filter.status && filter.status !== 'all' && t.status !== filter.status) return false;
    if (start !== null || end !== null) {
      const lo = start ?? -Infinity;
      const hi = end ?? Infinity;
      const inWindow =
        t.scheduledPeriods.length > 0
          ? t.scheduledPeriods.some((p) => p >= lo && p <= hi)
          : t.originalTime >= lo && t.originalTime <= hi;
      if (!inWindow) return false;
    }
    if (q) {
      const haystack = [
        t.taskId,
        t.category,
        t.reasonText,
        TRACE_REASON_LABELS[t.reasons[0] ?? 'earlier-deadline'],
        ...t.reasons.map((r) => TRACE_REASON_LABELS[r]),
        ...t.bindingConstraints,
        ...t.observed,
        ...t.inferred,
        ...t.recordedDecisions.map((d) => `${d.action} ${d.reason}`),
      ]
        .join(' ')
        .toLowerCase();
      if (!haystack.includes(q)) return false;
    }
    return true;
  });
}

export function decisionTracesToCsv(traces: DecisionTrace[]): string {
  const headers = [
    'taskId',
    'policy',
    'status',
    'priority',
    'flexible',
    'tokens',
    'arrivalBucket',
    'deadlineBucket',
    'firstExecutionBucket',
    'completionBucket',
    'onTime',
    'scheduledBuckets',
    'prepaidTokens',
    'overflowTokens',
    'rescueTokens',
    'retryTokens',
    'overflowCostAttributed',
    'reasons',
    'reasonText',
    'bindingConstraints',
    'observed',
    'inferred',
    'recordedDecisions',
    'baselineStatus',
    'baselineCompletionBucket',
    'baselineOverflowTokens',
    'attributedCostDifference',
    'completionTimeDifference',
  ];
  const rows = traces.map((t) => [
    t.taskId,
    t.policy,
    t.status,
    t.priority,
    t.flexible ? 'yes' : 'no',
    t.tokens,
    t.originalTime,
    t.deadline,
    t.firstExecutionPeriod ?? 'N/A',
    t.newTime ?? 'N/A',
    t.onTime ? 'yes' : 'no',
    t.scheduledPeriods.join(' '),
    t.prepaidTokens,
    t.overflowTokens,
    t.rescueTokens,
    t.retryTokens,
    t.overflowCostAttributed,
    t.reasons.join('; '),
    t.reasonText,
    t.bindingConstraints.join(' | '),
    t.observed.join(' | '),
    t.inferred.join(' | '),
    t.recordedDecisions.map((d) => `B${d.period}:${d.action}:${d.reason}`).join(' | '),
    t.counterfactual?.baselineStatus ?? 'N/A',
    t.counterfactual?.baselineCompletedAt ?? 'N/A',
    t.counterfactual?.baselineOverflowTokens ?? 'N/A',
    t.counterfactual?.attributedCostDifference ?? 'N/A',
    t.counterfactual?.completionTimeDifference ?? 'N/A',
  ]);
  return toCsv(headers, rows);
}
