import { runAlgorithm } from './scheduler/algorithms';
import {
  algorithmInfo,
  type AlgorithmId,
  type AlgorithmResult,
  type ObjectiveWeights,
  type Scenario,
} from './scheduler/model';
import { formatMoney, formatPercent, formatTokens } from './finance';
import { buildReproducibility, type ReproducibilityInfo } from './reproducibility';
import { APP_VERSION, ENGINE_VERSION } from './version';

export const RESCUE_ELIGIBILITY_CRITERIA = [
  'Task has already arrived (arrivalTime ≤ current bucket) and is ready (not in retry backoff).',
  'Task is not permanently failed or completed and still has unprocessed tokens.',
  'Task is marked flexible; non-flexible committed work is never moved.',
  'Task is non-urgent (priority 1–3); priority 4–5 urgent work uses the regular policy and overflow rules.',
  'Task deadline is at or after the current bucket (deadline ≥ current bucket) so rescuing cannot run a task after its deadline.',
  'Only prepaid capacity that would otherwise expire unused at the end of the current bucket is used; overflow is never used and capacity is never created.',
] as const;

export interface RescuePeriodRow {
  period: number;
  label: string;
  prepaidAvailable: number;
  /** Expired unused prepaid in the baseline (FCFS) run. */
  baselineExpired: number;
  /** Expired unused prepaid in the optimised run without the rescue pass. */
  optimisedExpired: number;
  /** Expired unused prepaid in the optimised run with the rescue pass. */
  optimisedExpiredAfterRescue: number;
  /** Expired capacity recovered in this bucket (optimised unchanged → with rescue). */
  recoveredTokens: number;
  /** Arrived, unfinished, flexible, non-urgent candidate tasks left at bucket end in the unchanged run. */
  unfinishedFlexibleCandidates: number;
  eligibleRescueEntries: number;
  explanation: string;
}

export interface RescueTaskMove {
  taskId: string;
  tokens: number;
  deadline: number;
  priority: number;
}

export interface CapacityRescueReport {
  app: string;
  appVersion: string;
  engineVersion: string;
  algorithm: AlgorithmId;
  algorithmLabel: string;
  baselineAlgorithm: 'fcfs';
  currency: string;
  capacity: {
    totalPrepaidAvailable: number;
    baselineExpiredUnused: number;
    optimisedExpiredUnused: number;
    optimisedExpiredAfterRescue: number;
    /** baselineExpiredUnused − optimisedExpiredUnused (unchanged policy). Positive = less capacity expires. */
    netExpiredReductionVsBaseline: number;
    /** Gross tokens allocated by the rescue pass. */
    recoveredCapacity: number;
    /** Gross tokens lifted out of buckets where prepaid capacity would have expired unused. */
    recoveredByRescue: number;
    /** Net change in total horizon unused prepaid after rescue (can be smaller than gross recovery when later slack appears). */
    netExpiredReductionByRescue: number;
    recoveryShare: number | null;
  };
  utilisation: {
    baseline: number;
    optimisedBeforeRescue: number;
    optimisedAfterRescue: number;
    improvementPpVsBaseline: number;
    rescueImprovementPp: number;
    note: string;
  };
  expenditure: {
    baselineOverflowCost: number;
    optimisedOverflowCostBeforeRescue: number;
    optimisedOverflowCostAfterRescue: number;
    /** baseline overflow cost − optimised (unchanged) overflow cost. Modelled, not realised cash. */
    modelledExpenditureReduction: number;
    /** baseline overflow cost − optimised (with rescue) overflow cost. */
    modelledExpenditureReductionAfterRescue: number;
    /** FCFS minus the policy before rescue. */
    overflowTokensAvoided: number;
    /** Same policy before minus after rescue. These signed differences include downstream effects. */
    rescueOverflowDelta: number;
    rescueSpendDelta: number;
    note: string;
  };
  tasks: {
    rescuedTasksMoved: number;
    rescuedTaskIds: string[];
    rescuedEntries: RescueTaskMove[];
    acceleratedTasks: number;
    newlyCompletedTasks: number;
    additionallyDelayedTasks: number;
    additionalDelayBuckets: number;
    note: string;
  };
  serviceQuality: {
    before: {
      completionRate: number;
      deadlineCompliance: number;
      deadlineViolations: number;
      deferredTasks: number;
      permanentlyFailedTasks: number;
      meanWaitingBuckets: number | null;
      totalEstimatedCost: number;
    };
    after: {
      completionRate: number;
      deadlineCompliance: number;
      deadlineViolations: number;
      deferredTasks: number;
      permanentlyFailedTasks: number;
      meanWaitingBuckets: number | null;
      totalEstimatedCost: number;
    };
    completionRateDelta: number;
    deadlineComplianceDelta: number;
    deadlineViolationsDelta: number;
    totalEstimatedCostDelta: number;
    notes: string[];
  };
  periods: RescuePeriodRow[];
  eligibility: {
    criteria: readonly string[];
    explanation: string;
    hadEligibleTasks: boolean;
  };
  verification: {
    conservationOk: boolean;
    noOverflowAddedByRescue: boolean;
    noArtificialCapacity: boolean;
    noDoubleUse: boolean;
    noPreArrivalRescue: boolean;
    rescueWithinExpiredUnused: boolean;
    checks: { name: string; ok: boolean; detail: string }[];
  };
  notes: string[];
  reproducible: ReproducibilityInfo;
}

export interface BuildRescueReportInput {
  scenario: Scenario;
  algorithm: AlgorithmId;
  weights: ObjectiveWeights;
  scenarioName?: string;
  taskSource?: 'generated' | 'imported' | 'unknown';
  /** Pre-computed runs (used by tests / callers that already ran the simulations). */
  baseline?: AlgorithmResult;
  optimisedBefore?: AlgorithmResult;
  optimisedAfter?: AlgorithmResult;
}

function sum(values: number[]): number {
  let total = 0;
  for (const v of values) total += v;
  return total;
}

/**
 * Count arrived, unfinished, flexible, non-urgent tasks at the end of bucket `t`
 * in the given run. This is a conservative upper bound on eligibility: tasks still
 * in retry backoff are included, while the simulator's rescue pass additionally
 * checks retry readiness at run time.
 */
function unfinishedFlexibleCandidatesAt(
  scenario: Scenario,
  outcomes: Map<string, { status: string; completedAt: number | null }>,
  t: number,
): number {
  let count = 0;
  for (const task of scenario.tasks) {
    if (!task.flexible) continue;
    if (task.priority >= 4) continue;
    if (task.arrivalTime > t) continue;
    if (task.deadline < t) continue;
    const o = outcomes.get(task.id);
    if (o?.status === 'completed' && o.completedAt !== null && o.completedAt <= t) continue;
    count++;
  }
  return count;
}

/** Build the capacity rescue report for `algorithm` versus FCFS on one prepared scenario. */
export function buildRescueReport(input: BuildRescueReportInput): CapacityRescueReport {
  const { scenario, algorithm, weights } = input;
  const currency = scenario.config.currency;
  const baseline = input.baseline ?? runAlgorithm('fcfs', scenario, { includeDetails: true, weights });
  const before =
    input.optimisedBefore ??
    (algorithm === 'fcfs' && !input.baseline
      ? baseline
      : runAlgorithm(algorithm, scenario, { includeDetails: true, weights }));
  const after =
    input.optimisedAfter ?? runAlgorithm(algorithm, scenario, { includeDetails: true, weights, rescueExpiring: true });

  const P = scenario.buckets.length;
  const baselineBuckets = baseline.buckets;
  const beforeBuckets = before.buckets;
  const afterBuckets = after.buckets;
  const rescueSummary = after.rescue;
  const rescuedEntries: RescueTaskMove[] = (rescueSummary?.entries ?? []).map((e) => ({
    taskId: e.taskId,
    tokens: e.tokens,
    deadline: e.deadline,
    priority: e.priority,
  }));
  const rescuedTaskIds = [...new Set(rescuedEntries.map((e) => e.taskId))];

  const periods: RescuePeriodRow[] = [];
  const beforeOutcomes = new Map((before.taskOutcomes ?? []).map((o) => [o.id, o]));
  for (let t = 0; t < P; t++) {
    const bBase = baselineBuckets[t];
    const bBefore = beforeBuckets[t];
    const bAfter = afterBuckets[t];
    const baselineExpired = bBase?.unusedPrepaid ?? 0;
    const optimisedExpired = bBefore?.unusedPrepaid ?? 0;
    const optimisedExpiredAfterRescue = bAfter?.unusedPrepaid ?? 0;
    const recoveredTokens = rescueSummary?.byPeriod[t] ?? 0;
    const unfinishedCandidates = unfinishedFlexibleCandidatesAt(scenario, beforeOutcomes, t);
    const eligibleEntries = (rescueSummary?.entries ?? []).filter((e) => e.period === t).length;
    let explanation: string;
    if (bBefore?.exhausted) explanation = 'Capacity exhausted by a failure event; nothing to rescue.';
    else if (recoveredTokens > 0) explanation = `${formatTokens(recoveredTokens)} expiring prepaid tokens were assigned to eligible flexible work.`;
    else if (optimisedExpired <= 0) explanation = 'No prepaid capacity expired unused in this bucket.';
    else if (unfinishedCandidates === 0) explanation = 'No arrived, unfinished, flexible, non-urgent task remained at bucket end; all eligible work had already been served.';
    else explanation = 'Unfinished flexible candidates existed, but none was ready (arrival/retry backoff/final status) when the rescue pass ran.';
    periods.push({
      period: t,
      label: bBefore?.label ?? bBase?.label ?? `B${t}`,
      prepaidAvailable: bBefore?.prepaidAvailable ?? bBase?.prepaidAvailable ?? 0,
      baselineExpired,
      optimisedExpired,
      optimisedExpiredAfterRescue,
      recoveredTokens,
      unfinishedFlexibleCandidates: unfinishedCandidates,
      eligibleRescueEntries: eligibleEntries,
      explanation,
    });
  }

  const baselineExpiredUnused = sum(baselineBuckets.map((b) => b.unusedPrepaid));
  const optimisedExpiredUnused = sum(beforeBuckets.map((b) => b.unusedPrepaid));
  const optimisedExpiredAfterRescue = sum(afterBuckets.map((b) => b.unusedPrepaid));
  // Gross recovery counts only actual rescue entries. Earlier allocations can
  // change later readiness and exposure to temporary failure windows.
  // Rescuing work early can leave more prepaid unused in later buckets, so the net
  // horizon expiry reduction can legitimately be smaller than gross recovered tokens.
  const recoveredCapacity = sum(periods.map((p) => p.recoveredTokens));
  const netExpiredReductionByRescue = optimisedExpiredUnused - optimisedExpiredAfterRescue;
  const netExpiredReductionVsBaseline = baselineExpiredUnused - optimisedExpiredUnused;
  const totalPrepaidAvailable = before.metrics.totalPrepaidAvailable;
  const recoveryShare = recoveredCapacity + optimisedExpiredAfterRescue > 0
    ? recoveredCapacity / (recoveredCapacity + optimisedExpiredAfterRescue) : null;

  const baselineOverflowCost = baseline.metrics.overflowCost;
  const beforeOverflowCost = before.metrics.overflowCost;
  const afterOverflowCost = after.metrics.overflowCost;
  const modelledExpenditureReduction = baselineOverflowCost - beforeOverflowCost;
  const modelledExpenditureReductionAfterRescue = baselineOverflowCost - afterOverflowCost;

  // Task-level movement: compare completion periods between the unchanged and rescue-enabled runs.
  const beforeById = beforeOutcomes;
  let acceleratedTasks = 0;
  let newlyCompletedTasks = 0;
  let additionallyDelayedTasks = 0;
  let additionalDelayBuckets = 0;
  for (const o of after.taskOutcomes ?? []) {
    const prev = beforeById.get(o.id);
    if (!prev) continue;
    const wasCompleted = prev.status === 'completed' && prev.completedAt !== null;
    const isCompleted = o.status === 'completed' && o.completedAt !== null;
    if (!wasCompleted && isCompleted) {
      newlyCompletedTasks++;
      if (o.completedAt !== null) {
        acceleratedTasks++;
      }
      continue;
    }
    if (wasCompleted && isCompleted && prev.completedAt !== null && o.completedAt !== null) {
      if (o.completedAt < prev.completedAt) acceleratedTasks++;
      else if (o.completedAt > prev.completedAt) {
        additionallyDelayedTasks++;
        additionalDelayBuckets += o.completedAt - prev.completedAt;
      }
    } else if (wasCompleted && !isCompleted) {
      additionallyDelayedTasks++;
    }
  }

  const sqNotes: string[] = [];
  const completionDelta = after.metrics.completionRate - before.metrics.completionRate;
  const complianceDelta = after.metrics.deadlineCompliance - before.metrics.deadlineCompliance;
  const violationsDelta = after.metrics.deadlineViolations - before.metrics.deadlineViolations;
  if (Math.abs(completionDelta) > 1e-12) sqNotes.push(`Task completion rate changed by ${(completionDelta * 100).toFixed(2)} pp.`);
  if (Math.abs(complianceDelta) > 1e-12) sqNotes.push(`On-time completion changed by ${(complianceDelta * 100).toFixed(2)} pp.`);
  if (after.metrics.deferredTasks > before.metrics.deferredTasks) sqNotes.push(`${after.metrics.deferredTasks - before.metrics.deferredTasks} more task(s) were left unfinished.`);
  if (after.metrics.permanentlyFailedTasks > before.metrics.permanentlyFailedTasks) sqNotes.push(`${after.metrics.permanentlyFailedTasks - before.metrics.permanentlyFailedTasks} more task(s) permanently failed.`);
  if (acceleratedTasks > 0) sqNotes.push(`${acceleratedTasks} task(s) completed or advanced earlier.`);
  if (newlyCompletedTasks > 0) sqNotes.push(`${newlyCompletedTasks} task(s) completed that were previously unfinished.`);
  if (additionallyDelayedTasks > 0) sqNotes.push(`${additionallyDelayedTasks} task(s) completed later (${additionalDelayBuckets} bucket(s) total) after rescue.`);
  if (sqNotes.length === 0) sqNotes.push('No service-quality change was detected between the unchanged and rescue-enabled runs.');

  const hadEligibleTasks = recoveredCapacity > 0 || rescuedEntries.length > 0;
  let explanation: string;
  if (hadEligibleTasks) {
    explanation = `${rescuedTaskIds.length} eligible flexible task(s) used ${formatTokens(recoveredCapacity)} tokens (${formatPercent(recoveryShare)} of capacity left after normal allocations in the rescue run). Net expiry reduction across the horizon was ${formatTokens(netExpiredReductionByRescue)} tokens.`;
  } else if (optimisedExpiredUnused <= 0) {
    explanation = 'No prepaid capacity expired unused in the unchanged optimised run, so there was nothing to rescue. All unused-capacity figures are zero.';
  } else if (periods.every((p) => !p.optimisedExpired || p.unfinishedFlexibleCandidates === 0)) {
    explanation = `${formatTokens(optimisedExpiredUnused)} prepaid tokens expired. No unfinished, arrived, flexible, non-urgent work with a valid deadline remained in the buckets with spare capacity.`;
  } else {
    explanation = `${formatTokens(optimisedExpiredUnused)} prepaid tokens expired unused while candidate flexible tasks existed at bucket end, but none passed the simulator's readiness rules (arrival, retry backoff) at rescue time; nothing was moved.`;
  }

  // Verification checks on actual simulator outputs.
  const checks: { name: string; ok: boolean; detail: string }[] = [];
  // Check each bucket below, since offsetting errors can cancel in the total.
  const afterBucketPrepaid = sum(afterBuckets.map((b) => b.prepaidUsed));
  const afterBucketUnused = sum(afterBuckets.map((b) => b.unusedPrepaid));
  const afterBucketAvailable = sum(afterBuckets.map((b) => b.prepaidAvailable));
  const bucketConservation = afterBuckets.every(b => b.unusedPrepaid >= 0 && b.prepaidUsed >= 0 &&
    b.prepaidUsed + b.unusedPrepaid === b.prepaidAvailable) && Math.abs(afterBucketPrepaid + afterBucketUnused - afterBucketAvailable) <= 1e-6;
  const scheduleTotal = sum((after.schedule ?? []).map((e) => e.tokens));
  const outcomeTotal = sum((after.taskOutcomes ?? []).map((o) => o.consumedTokens));
  const consumedVsScheduled = Math.abs(scheduleTotal - outcomeTotal) <= 1e-6;
  const prepaidPlusOverflow = Math.abs(after.metrics.prepaidUsed + after.metrics.overflowTokens - after.metrics.consumedTokens) <= 1e-6;
  checks.push({
    name: 'bucket-capacity-conservation',
    ok: bucketConservation,
    detail: `prepaidUsed ${afterBucketPrepaid} + unusedPrepaid ${afterBucketUnused} = prepaidAvailable ${afterBucketAvailable}`,
  });
  checks.push({
    name: 'schedule-vs-outcome-tokens',
    ok: consumedVsScheduled,
    detail: `schedule tokens ${scheduleTotal} vs outcome consumed tokens ${outcomeTotal}`,
  });
  checks.push({
    name: 'prepaid-plus-overflow-conservation',
    ok: prepaidPlusOverflow,
    detail: `prepaidUsed ${after.metrics.prepaidUsed} + overflowTokens ${after.metrics.overflowTokens} = consumedTokens ${after.metrics.consumedTokens}`,
  });

  const rescueOverflowTokens = (after.schedule ?? []).filter((e) => e.rescue).reduce((a, e) => a + e.overflowTokens, 0);
  const rescuePrepaidTokens = (after.schedule ?? []).filter((e) => e.rescue).reduce((a, e) => a + e.prepaidTokens, 0);
  const rescueScheduleTokens = sum((after.schedule ?? []).filter((e) => e.rescue).map((e) => e.tokens));
  const rescueSummaryTokens = rescueSummary?.tokens ?? 0;
  const regular = Array<number>(P).fill(0);
  const rescued = Array<number>(P).fill(0);
  const attempts = new Map<string, number>();
  const demand = new Map(scenario.tasks.map((task) => [task.id, task.tokens]));
  let attemptsWithinDemand = true;
  for (const entry of after.schedule ?? []) {
    const totals = entry.rescue ? rescued : regular;
    totals[entry.period] = (totals[entry.period] ?? 0) + entry.prepaidTokens;
    const key = `${entry.taskId}:${entry.attempt}`;
    const used = (attempts.get(key) ?? 0) + entry.tokens;
    if (used > (demand.get(entry.taskId) ?? 0)) attemptsWithinDemand = false;
    attempts.set(key, used);
  }

  const taskArrival = new Map(scenario.tasks.map((task) => [task.id, task.arrivalTime]));
  const taskDeadline = new Map(scenario.tasks.map((task) => [task.id, task.deadline]));
  const rescueEntries = (after.schedule ?? []).filter((e) => e.rescue);
  const noPreArrivalRescue = rescueEntries.every((e) => (taskArrival.get(e.taskId) ?? Number.POSITIVE_INFINITY) <= e.period);
  const noRescueBeforeDeadline = rescueEntries.every((e) => (taskDeadline.get(e.taskId) ?? Number.NEGATIVE_INFINITY) >= e.period);
  const withinExpired = afterBuckets.every((b, i) => rescued[i]! <= b.prepaidAvailable - regular[i]!);
  const noOverflowAddedByRescue = rescueOverflowTokens === 0;
  const noArtificialCapacity = Math.abs(after.metrics.totalPrepaidAvailable - before.metrics.totalPrepaidAvailable) <= 1e-6 && after.metrics.prepaidUsed <= before.metrics.totalPrepaidAvailable + 1e-6;
  const noDoubleUse =
    attemptsWithinDemand && withinExpired &&
    afterBuckets.every((b, i) => regular[i]! + rescued[i]! === b.prepaidUsed && rescued[i] === periods[i]?.recoveredTokens) &&
    rescuePrepaidTokens === rescueScheduleTokens &&
    rescueScheduleTokens === rescueSummaryTokens &&
    Math.abs(rescueSummaryTokens - recoveredCapacity) <= 1e-6;
  checks.push({ name: 'no-overflow-added-by-rescue', ok: noOverflowAddedByRescue, detail: `rescue overflow ${rescueOverflowTokens}; overflow delta ${after.metrics.overflowTokens - before.metrics.overflowTokens}` });
  checks.push({ name: 'no-artificial-capacity', ok: noArtificialCapacity, detail: `available ${before.metrics.totalPrepaidAvailable} → ${after.metrics.totalPrepaidAvailable}` });
  checks.push({ name: 'no-double-use', ok: noDoubleUse, detail: `rescue schedule tokens ${rescueScheduleTokens}; summary tokens ${rescueSummaryTokens}; gross recovery ${recoveredCapacity}, net expiry reduction ${netExpiredReductionByRescue}` });
  checks.push({ name: 'no-pre-arrival-rescue', ok: noPreArrivalRescue && noRescueBeforeDeadline, detail: `rescue entries checked against arrival and deadline (${rescueEntries.length} entries)` });
  checks.push({ name: 'rescue-within-expired-unused', ok: withinExpired, detail: `Checked rescue against remaining prepaid capacity in each of ${P} buckets.` });

  const verification = {
    conservationOk: bucketConservation && consumedVsScheduled && prepaidPlusOverflow,
    noOverflowAddedByRescue,
    noArtificialCapacity,
    noDoubleUse,
    noPreArrivalRescue: noPreArrivalRescue && noRescueBeforeDeadline,
    rescueWithinExpiredUnused: withinExpired,
    checks,
  };

  const utilisationNote =
    'Utilisation is the share of effective prepaid capacity consumed. Higher utilisation means less capacity expired unused — a modelled allocation improvement, not a cash refund or transferable credit.';
  const expenditureNote =
    'Avoided overflow expenditure is modelled future spending that no longer occurs in the simulation, using the illustrative overflow price. It is not realised cash, revenue or a provider credit.';

  return {
    app: 'TokenFlux',
    appVersion: APP_VERSION,
    engineVersion: ENGINE_VERSION,
    algorithm,
    algorithmLabel: algorithmInfo(algorithm).label,
    baselineAlgorithm: 'fcfs',
    currency,
    capacity: {
      totalPrepaidAvailable,
      baselineExpiredUnused,
      optimisedExpiredUnused,
      optimisedExpiredAfterRescue,
      netExpiredReductionVsBaseline,
      recoveredCapacity,
      recoveredByRescue: recoveredCapacity,
      netExpiredReductionByRescue,
      recoveryShare,
    },
    utilisation: {
      baseline: baseline.metrics.capacityUtilization,
      optimisedBeforeRescue: before.metrics.capacityUtilization,
      optimisedAfterRescue: after.metrics.capacityUtilization,
      improvementPpVsBaseline: (before.metrics.capacityUtilization - baseline.metrics.capacityUtilization) * 100,
      rescueImprovementPp: (after.metrics.capacityUtilization - before.metrics.capacityUtilization) * 100,
      note: utilisationNote,
    },
    expenditure: {
      baselineOverflowCost,
      optimisedOverflowCostBeforeRescue: beforeOverflowCost,
      optimisedOverflowCostAfterRescue: afterOverflowCost,
      modelledExpenditureReduction,
      modelledExpenditureReductionAfterRescue,
      rescueOverflowDelta: before.metrics.overflowTokens - after.metrics.overflowTokens,
      rescueSpendDelta: beforeOverflowCost - afterOverflowCost,
      overflowTokensAvoided: baseline.metrics.overflowTokens - before.metrics.overflowTokens,
      note: expenditureNote,
    },
    tasks: {
      rescuedTasksMoved: rescuedTaskIds.length,
      rescuedTaskIds,
      rescuedEntries,
      acceleratedTasks,
      newlyCompletedTasks,
      additionallyDelayedTasks,
      additionalDelayBuckets,
      note: 'Rescued tasks are those that received otherwise-expiring prepaid capacity in the dedicated rescue pass; accelerated/newly-completed tasks compare the unchanged and rescue-enabled runs task by task.',
    },
    serviceQuality: {
      before: {
        completionRate: before.metrics.completionRate,
        deadlineCompliance: before.metrics.deadlineCompliance,
        deadlineViolations: before.metrics.deadlineViolations,
        deferredTasks: before.metrics.deferredTasks,
        permanentlyFailedTasks: before.metrics.permanentlyFailedTasks,
        meanWaitingBuckets: before.metrics.meanWaitingBuckets,
        totalEstimatedCost: before.metrics.totalEstimatedCost,
      },
      after: {
        completionRate: after.metrics.completionRate,
        deadlineCompliance: after.metrics.deadlineCompliance,
        deadlineViolations: after.metrics.deadlineViolations,
        deferredTasks: after.metrics.deferredTasks,
        permanentlyFailedTasks: after.metrics.permanentlyFailedTasks,
        meanWaitingBuckets: after.metrics.meanWaitingBuckets,
        totalEstimatedCost: after.metrics.totalEstimatedCost,
      },
      completionRateDelta: completionDelta,
      deadlineComplianceDelta: complianceDelta,
      deadlineViolationsDelta: violationsDelta,
      totalEstimatedCostDelta: after.metrics.totalEstimatedCost - before.metrics.totalEstimatedCost,
      notes: sqNotes,
    },
    periods,
    eligibility: {
      criteria: RESCUE_ELIGIBILITY_CRITERIA,
      explanation,
      hadEligibleTasks,
    },
    verification,
    notes: [
      'Expiring unused prepaid capacity is treated as value that expires — never as a monetary credit or refund. Recovered capacity is capacity the user already paid for in the modelled scenario.',
      'Gross recovery sums prepaid tokens assigned by the rescue pass. Net reduction compares expired tokens across both runs. Earlier work can free later capacity and change retry outcomes.',
      'The rescue pass is an additive analytical feature, off by default. Existing benchmark results are unchanged.',
      'PCADS can proactively defer flexible work. Other policies normally use all eligible work before expiry. Rescue allocations use prepaid tokens only. Later overflow and completions can change.',
    ],
    reproducible: buildReproducibility({
      seed: scenario.config.seed,
      algorithm,
      scenarioName: input.scenarioName ?? null,
      taskSource: input.taskSource ?? 'generated',
      taskCount: scenario.tasks.length,
      periods: scenario.config.periods,
      events: scenario.events,
      weights,
    }),
  };
}

export function rescueReportToText(report: CapacityRescueReport): string {
  const lines: string[] = [];
  lines.push(`TokenFlux ${APP_VERSION} — Capacity rescue analysis`);
  lines.push(`Engine: ${ENGINE_VERSION} · algorithm ${report.algorithmLabel} vs FCFS baseline · seed ${report.reproducible.seed ?? 'N/A'}`);
  lines.push('');
  lines.push(`Expired unused prepaid (baseline): ${formatTokens(report.capacity.baselineExpiredUnused)} tokens`);
  lines.push(`Expired unused prepaid (optimised, unchanged): ${formatTokens(report.capacity.optimisedExpiredUnused)} tokens`);
  lines.push(`Same policy before minus after rescue saved ${formatTokens(report.expenditure.rescueOverflowDelta)} overflow tokens and ${formatMoney(report.expenditure.rescueSpendDelta, report.currency, 6)} in raw spend. Net expiry reduction was ${formatTokens(report.capacity.netExpiredReductionByRescue)} tokens.`);
  lines.push(`Recovered expiring capacity (rescue pass): ${formatTokens(report.capacity.recoveredCapacity)} tokens`);
  lines.push(`Net expired-capacity reduction vs baseline: ${formatTokens(report.capacity.netExpiredReductionVsBaseline)} tokens`);
  lines.push(`Prepaid utilisation: ${formatPercent(report.utilisation.baseline)} → ${formatPercent(report.utilisation.optimisedBeforeRescue)} (unchanged) → ${formatPercent(report.utilisation.optimisedAfterRescue)} (with rescue)`);
  lines.push(`Modelled overflow expenditure reduction vs baseline: ${report.expenditure.modelledExpenditureReduction.toFixed(4)} ${report.currency}`);
  lines.push(`Tasks moved by rescue: ${report.tasks.rescuedTasksMoved}`);
  lines.push(`Eligibility: ${report.eligibility.explanation}`);
  lines.push('');
  lines.push('Service-quality comparison (unchanged → with rescue):');
  lines.push(`- Completion rate: ${formatPercent(report.serviceQuality.before.completionRate)} → ${formatPercent(report.serviceQuality.after.completionRate)}`);
  lines.push(`- On-time completion: ${formatPercent(report.serviceQuality.before.deadlineCompliance)} → ${formatPercent(report.serviceQuality.after.deadlineCompliance)}`);
  lines.push(`- Deferred tasks: ${report.serviceQuality.before.deferredTasks} → ${report.serviceQuality.after.deferredTasks}`);
  lines.push(`- Permanently failed tasks: ${report.serviceQuality.before.permanentlyFailedTasks} → ${report.serviceQuality.after.permanentlyFailedTasks}`);
  for (const n of report.serviceQuality.notes) lines.push(`- ${n}`);
  lines.push('');
  lines.push('Verification:');
  for (const c of report.verification.checks) lines.push(`- [${c.ok ? 'PASS' : 'FAIL'}] ${c.name}: ${c.detail}`);
  lines.push('');
  lines.push(report.notes.join('\n'));
  lines.push('');
  lines.push('Developed by Pratham Patil · AI-assisted prototype');
  return lines.join('\n');
}
