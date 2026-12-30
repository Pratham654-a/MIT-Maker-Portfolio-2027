import type { Task } from '../workload';
import { deterministicUniform } from '../rng';
import {
  algorithmInfo,
  computeObjective,
  effectiveFailureProbability,
  priorityFactor,
  resolveValidationSimulation,
  type AlgorithmId,
  type AlgorithmMeta,
  type AlgorithmResult,
  type BucketResult,
  type Metrics,
  type ObjectiveWeights,
  type PolicyDecision,
  type RescueSummary,
  type ScheduleEntry,
  type Scenario,
  type TaskOutcome,
  type ValidationSimulationOptions,
} from './model';

export interface PolicyParams {
  urgency: number;
  priority: number;
  size: number;
  overflowSlack: number;
  deadlineHorizon: number;
}

export const DEFAULT_POLICY_PARAMS: PolicyParams = {
  urgency: 1,
  priority: 1,
  size: 0.6,
  overflowSlack: 2,
  deadlineHorizon: 2,
};

export interface SimTaskState {
  task: Task;
  remaining: number;
  /** Total attempts started so far (execution or validation retries). */
  attempts: number;
  readyBucket: number;
  attemptTokens: number;
  attemptPrepaid: number;
  attemptOverflow: number;
  consumedPrepaid: number;
  consumedOverflow: number;
  retryTokens: number;
  failedAttempts: number;
  validationFailures: number;
  executionSucceeded: boolean;
  validationRejected: boolean;
  validated: boolean;
  /** Number of times a policy proactively deferred this task (bounded by the policy). */
  deferrals: number;
  firstExecution: number | null;
  completedAt: number | null;
  finalStatus: 'completed' | 'failed' | null;
}

export interface PolicyContext {
  period: number;
  prepaidAvailable: number;
  pendingTokens: number;
  validationRisk: number;
  validationRetryLimit: number;
  newDemand: number;
  validationBackoff: number;
  /** Retry releases already known from completed attempts in prior buckets. */
  retryQueue: readonly number[];
  /** Tasks that have arrived and are ready to run in this bucket. */
  pending: SimTaskState[];
  scenario: Scenario;
  weights: ObjectiveWeights;
  params: PolicyParams;
}

export interface Policy {
  id: AlgorithmId;
  params: PolicyParams;
  order(pending: SimTaskState[], ctx: PolicyContext): SimTaskState[];
  /** Maximum overflow tokens this task may use in the current bucket (0 = none). */
  overflowLimit(task: SimTaskState, ctx: PolicyContext): number;
  /**
   * Optional per-bucket token cap for a task. Returning 0 proactively defers the task
   * to a later bucket without consuming capacity. Default: no cap (Infinity).
   */
  bucketTokenLimit?(task: SimTaskState, ctx: PolicyContext): number;
  /** Optional observer called after the simulator actually allocates tokens to a task. */
  onAllocated?(task: SimTaskState, ctx: PolicyContext, prepaidTokens: number, overflowTokens: number): void;
  /** Optional accumulated, bounded policy decisions for explanation UIs. */
  decisions?: PolicyDecision[];
}

export interface SimulationOutput {
  metrics: Metrics;
  buckets: BucketResult[];
  schedule: ScheduleEntry[];
  outcomes: TaskOutcome[];
  meta: AlgorithmMeta;
  rescue?: RescueSummary;
  decisions?: PolicyDecision[];
}

export interface SimulationOptions {
  compact?: boolean;
  legacyV2?: boolean;
  /**
   * When true, after the regular policy pass for a bucket, any still-unused prepaid
   * capacity is offered to arrived, unfinished, flexible non-urgent tasks (deadline >=
   * current period) before it expires. Rescue never uses overflow, never runs a task
   * before its arrival/retry-ready bucket, and never double-counts tokens.
   */
  rescueExpiring?: boolean;
  /**
   * Optional simulated validation-retry mode. Defaults to OFF unless the scenario's
   * validationFailureRate is > 0. This is a synthetic reliability simulation and is
   * unrelated to the deterministic JSON validation engine.
   */
  validation?: ValidationSimulationOptions;
}

const MAX_POLICY_DECISIONS = 4000;

function pushDecision(list: PolicyDecision[], decision: PolicyDecision): void {
  if (list.length < MAX_POLICY_DECISIONS) list.push(decision);
}

/**
 * Time-stepped, preemptive token allocation simulator.
 *
 * Model rules (identical for every algorithm):
 *  - A task can only run in buckets t >= arrivalTime and after any retry backoff.
 *  - Each bucket's prepaid capacity expires at the end of that bucket (no carry-over).
 *  - Tasks may be split across buckets; each token consumes prepaid capacity first,
 *    then overflow if (and only if) the algorithm's policy allows overflow for that task.
 *  - When a task's final token is processed the attempt completes and a deterministic
 *    failure roll decides whether it failed. Failed attempts consume their tokens again
 *    on retry (up to retryLimit) with bounded exponential backoff min(2^(k-1), 4) buckets.
 *  - Nothing is discarded: unfinished tasks remain 'deferred' in the outcomes.
 */
export function simulatePolicy(
  scenario: Scenario,
  policy: Policy,
  weights: ObjectiveWeights,
  computeTimeMs = 0,
  options: SimulationOptions = {},
): SimulationOutput {
  const config = scenario.config;
  const rescueEnabled = options.rescueExpiring === true;
  const validation = resolveValidationSimulation(config, options.validation);
  const rescueEntries: NonNullable<SimulationOutput['rescue']>['entries'] = [];
  const rescueByPeriod = new Array<number>(Math.max(1, config.periods)).fill(0);
  let rescueTokens = 0;
  const rescueTasks = new Set<string>();
  const rescueTaskIds: string[] = [];
  const policyDecisions = options.compact ? undefined : policy.decisions;
  const P = config.periods;
  const pricePerToken = config.overflowPricePerMillion / 1_000_000;

  const states: SimTaskState[] = scenario.tasks.map((task) => ({
    task,
    remaining: task.tokens,
    attempts: 0,
    readyBucket: task.arrivalTime,
    attemptTokens: 0,
    attemptPrepaid: 0,
    attemptOverflow: 0,
    consumedPrepaid: 0,
    consumedOverflow: 0,
    retryTokens: 0,
    failedAttempts: 0,
    validationFailures: 0,
    executionSucceeded: false,
    validationRejected: false,
    validated: false,
    deferrals: 0,
    firstExecution: null,
    completedAt: null,
    finalStatus: null,
  }));

  const incomingByPeriod = new Array<number>(P).fill(0);
  const arrivals = Array.from({ length: P }, (): SimTaskState[] => []);
  for (const state of states) {
    const { arrivalTime, tokens } = state.task;
    arrivals[arrivalTime]?.push(state);
    if (arrivals[arrivalTime]) incomingByPeriod[arrivalTime]! += tokens;
  }
  let active: SimTaskState[] = [];
  const retryQueue = new Array<number>(P).fill(0);
  let repeatAttemptOverflowTokens = 0;

  const buckets: BucketResult[] = [];
  const schedule: ScheduleEntry[] = [];
  let cumulativePrepaidUsed = 0;
  let cumulativeOverflowTokens = 0;
  let cumulativeOverflowCost = 0;
  let totalFailures = 0;
  let totalRetryTokens = 0;
  let failureOverflowTokens = 0;
  let totalValidationFailures = 0;
  let validationRejectedOverflowTokens = 0;

  for (let t = 0; t < P; t++) {
    const bucket = scenario.buckets[t]!;
    const prepaidAvailable = bucket.available;
    let prepaidUsed = 0;
    let overflowTokens = 0;
    let scheduledTokens = 0;
    let completedTasks = 0;
    let failedAttempts = 0;

    for (const state of arrivals[t]!) active.push(state);
    const ready = active.filter((s) => s.remaining > 0 && s.finalStatus === null && s.readyBucket <= t);
    const ctx: PolicyContext = {
      period: t,
      prepaidAvailable,
      pendingTokens: ready.reduce((sum, s) => sum + s.remaining, 0),
      validationRisk: validation.enabled ? validation.failureRate : 0,
      validationRetryLimit: validation.retryLimit,
      newDemand: incomingByPeriod[t]!,
      validationBackoff: validation.retryBackoffBuckets,
      retryQueue,
      pending: ready,
      scenario,
      weights,
      params: policy.params,
    };
    // Let rolling predictors observe quiet buckets as well.
    const ordered = policy.order(ready, ctx);
    const completeAttempt = (state: SimTaskState, t: number): void => {
      const pFail = effectiveFailureProbability(scenario, state.task, t);
      // Common random numbers. Timing affects the event threshold only.
      const key = `${config.seed}:${state.task.id}:${state.attempts}`;
      const roll = deterministicUniform(options.legacyV2 ? `${key}:${t}` : key);
      const failed = pFail > 0 && roll < pFail;
      if (failed) {
        failedAttempts++;
        totalFailures++;
        state.failedAttempts++;
        state.retryTokens += state.attemptTokens;
        totalRetryTokens += state.attemptTokens;
        failureOverflowTokens += state.attemptOverflow;
        state.attemptTokens = 0;
        state.attemptPrepaid = 0;
        state.attemptOverflow = 0;
        state.attempts++;
        if (state.failedAttempts <= config.retryLimit) {
          const delay = Math.min(2 ** (state.failedAttempts - 1), 4);
          state.readyBucket = t + delay;
          if (policyDecisions) pushDecision(policyDecisions, {
            period: t, taskId: state.task.id, action: 'retry', attempt: state.attempts,
            deferUntil: state.readyBucket,
            reason: `Execution attempt ${state.attempts} failed. Retry eligible in bucket ${state.readyBucket}.`,
          });
          state.remaining = state.task.tokens;
          if (state.readyBucket < P) retryQueue[state.readyBucket]! += state.remaining;
        } else {
          state.finalStatus = 'failed';
          state.remaining = 0;
          if (policyDecisions) {
            pushDecision(policyDecisions, {
              period: t,
              taskId: state.task.id,
              action: 'fail',
              reason: `Execution retries exhausted after ${state.failedAttempts} failed attempt(s).`,
              attempt: state.attempts,
            });
          }
        }
        return;
      }

      // Execution succeeded. If simulated validation is enabled, a separate reproducible
      // roll decides whether the output is accepted or rejected and must be re-run.
      state.executionSucceeded = true;
      if (validation.enabled && validation.failureRate > 0) {
        const vRoll = deterministicUniform(options.legacyV2
          ? `${config.seed}:${state.task.id}:validation:${state.validationFailures}:${t}`
          : `${config.seed}:${state.task.id}:validation:${state.attempts}`);
        if (vRoll < validation.failureRate) {
          totalValidationFailures++;
          state.validationFailures++;
          state.retryTokens += state.attemptTokens;
          totalRetryTokens += state.attemptTokens;
          validationRejectedOverflowTokens += state.attemptOverflow;
          state.attemptTokens = 0;
          state.attemptPrepaid = 0;
          state.attemptOverflow = 0;
          state.attempts++;
          if (policyDecisions) {
            pushDecision(policyDecisions, {
              period: t,
              taskId: state.task.id,
              action: 'validate-reject',
              reason: `Simulated validation rejection #${state.validationFailures} at rate ${validation.failureRate.toFixed(3)}.`,
              attempt: state.attempts,
            });
          }
          if (state.validationFailures <= validation.retryLimit) {
            const base = validation.retryBackoffBuckets;
            const delay = Math.min(8, Math.max(0, base) * 2 ** (state.validationFailures - 1));
            // At least one full bucket between attempts: the per-bucket loop visits each task once.
            state.readyBucket = t + Math.max(1, delay);
            state.remaining = state.task.tokens;
            if (state.readyBucket < P) retryQueue[state.readyBucket]! += state.remaining;
            if (policyDecisions) {
              pushDecision(policyDecisions, {
                period: t,
                taskId: state.task.id,
                action: 'retry',
                reason: `Validation retry ${state.validationFailures}/${validation.retryLimit} scheduled for bucket ${state.readyBucket}.`,
                deferUntil: state.readyBucket,
              });
            }
          } else {
            state.finalStatus = 'failed';
            state.validationRejected = true;
            state.remaining = 0;
            if (policyDecisions) {
              pushDecision(policyDecisions, {
                period: t,
                taskId: state.task.id,
                action: 'fail',
                reason: `Simulated validation retries exhausted after ${state.validationFailures} rejection(s).`,
                attempt: state.attempts,
              });
            }
          }
          return;
        }
      }

      state.finalStatus = 'completed';
      state.validated = true;
      state.completedAt = t;
      completedTasks++;
      if (policyDecisions) {
        pushDecision(policyDecisions, {
          period: t,
          taskId: state.task.id,
          action: 'complete',
          reason: validation.enabled
            ? 'Execution and simulated validation accepted the output.'
            : 'Execution completed within the simulated horizon.',
        });
      }
    };

    for (const state of ordered) {
      if (state.remaining <= 0 || state.finalStatus !== null || state.readyBucket > t) continue;
      const prepaidRemaining = prepaidAvailable - prepaidUsed;
      ctx.prepaidAvailable = prepaidRemaining;
      const allowance = Math.max(0, policy.overflowLimit(state, ctx));
      if (allowance <= 0 && prepaidRemaining <= 0) continue;
      // Optional proactive deferral: a policy may cap (or zero) tokens processed for this
      // task in this bucket. Deferred tasks keep remaining tokens and become ready next bucket.
      const policyCap = policy.bucketTokenLimit ? Math.max(0, policy.bucketTokenLimit(state, ctx)) : Number.POSITIVE_INFINITY;
      if (policyCap <= 0) {
        state.deferrals++;
        continue;
      }
      const capacityForTask = Math.min(policyCap, prepaidRemaining + allowance);
      const exec = Math.min(state.remaining, capacityForTask);
      if (exec <= 0) continue;

      const usePrepaid = Math.min(exec, prepaidRemaining);
      const useOverflow = exec - usePrepaid;
      prepaidUsed += usePrepaid;
      overflowTokens += useOverflow;
      scheduledTokens += exec;
      ctx.pendingTokens -= exec;

      if (state.firstExecution === null) state.firstExecution = t;
      state.remaining -= exec;
      state.consumedPrepaid += usePrepaid;
      state.consumedOverflow += useOverflow;
      state.attemptTokens += exec;
      state.attemptPrepaid += usePrepaid;
      state.attemptOverflow += useOverflow;

      if (state.attempts > 0) repeatAttemptOverflowTokens += useOverflow;
      if (!options.compact) schedule.push({
        period: t,
        taskId: state.task.id,
        tokens: exec,
        prepaidTokens: usePrepaid,
        overflowTokens: useOverflow,
        priority: state.task.priority,
        partial: state.remaining > 0,
        attempt: state.attempts + 1,
      });
      if (!options.compact) policy.onAllocated?.(state, ctx, usePrepaid, useOverflow);

      if (state.remaining === 0) completeAttempt(state, t);
    }

    if (rescueEnabled) {
      // Rescue pass: use prepaid capacity that would otherwise expire unused on arrived,
      // unfinished, flexible, non-urgent work due at or after this bucket. No overflow,
      // no pre-arrival execution, no double allocation (remaining tokens are decremented).
      let leftover = prepaidAvailable - prepaidUsed;
      if (leftover > 0) {
        const eligible = ready
          .filter(
            (s) =>
              s.remaining > 0 &&
              s.finalStatus === null &&
              s.readyBucket <= t &&
              s.task.arrivalTime <= t &&
              s.task.flexible &&
              s.task.priority < 4 &&
              s.task.deadline >= t &&
              s.task.deadline >= s.task.arrivalTime,
          )
          .sort((a, b) => a.task.deadline - b.task.deadline || b.attempts - a.attempts || b.task.priority - a.task.priority || a.task.index - b.task.index);
        for (const state of eligible) {
          if (leftover <= 0 || state.remaining <= 0 || state.finalStatus !== null) continue;
          const exec = Math.min(state.remaining, leftover);
          if (exec <= 0) continue;
          leftover -= exec;
          prepaidUsed += exec;
          scheduledTokens += exec;
          rescueTokens += exec;
          rescueByPeriod[t] = (rescueByPeriod[t] ?? 0) + exec;
          if (!rescueTasks.has(state.task.id)) {
            rescueTasks.add(state.task.id);
            rescueTaskIds.push(state.task.id);
          }
          rescueEntries.push({ period: t, taskId: state.task.id, tokens: exec, deadline: state.task.deadline, priority: state.task.priority });
          if (policyDecisions) {
            pushDecision(policyDecisions, {
              period: t,
              taskId: state.task.id,
              action: 'rescue',
              reason: 'Allocated expiring unused prepaid capacity to arrived flexible non-urgent work.',
              prepaidTokens: exec,
              overflowTokens: 0,
            });
          }
          if (state.firstExecution === null) state.firstExecution = t;
          state.remaining -= exec;
          state.consumedPrepaid += exec;
          state.attemptTokens += exec;
          state.attemptPrepaid += exec;
          if (!options.compact) schedule.push({
            period: t,
            taskId: state.task.id,
            tokens: exec,
            prepaidTokens: exec,
            overflowTokens: 0,
            priority: state.task.priority,
            partial: state.remaining > 0,
            attempt: state.attempts + 1,
            rescue: true,
          });
          if (state.remaining === 0) completeAttempt(state, t);
        }
      }
    }

    const unusedPrepaid = Math.max(0, prepaidAvailable - prepaidUsed);
    const overflowCost = overflowTokens * pricePerToken;
    cumulativePrepaidUsed += prepaidUsed;
    cumulativeOverflowTokens += overflowTokens;
    cumulativeOverflowCost += overflowCost;
    active = active.filter((s) => s.finalStatus === null && s.remaining > 0);
    const pendingEnd = active.length;

    buckets.push({
      period: t,
      label: bucket.label,
      startHour: bucket.startHour,
      endHour: bucket.endHour,
      baseCapacity: bucket.baseCapacity,
      capacity: bucket.available + bucket.reserved,
      reserved: bucket.reserved,
      baseAvailable: bucket.baseAvailable,
      prepaidAvailable,
      incomingDemand: incomingByPeriod[t] ?? 0,
      scheduledTokens,
      prepaidUsed,
      overflowTokens,
      unusedPrepaid,
      overflowCost,
      completedTasks,
      failedAttempts,
      pendingEnd,
      reductionFraction: bucket.reductionFraction,
      exhausted: bucket.exhausted,
      cumulativePrepaidUsed,
      cumulativeOverflowTokens,
      cumulativeOverflowCost,
    });
  }

  // Build outcomes (nothing is silently dropped).
  const outcomes: TaskOutcome[] = states.map((s) => {
    const status: TaskOutcome['status'] = s.finalStatus === 'completed' ? 'completed' : s.finalStatus === 'failed' ? 'failed' : 'deferred';
    const completedAt = s.completedAt;
    const waitingBuckets = completedAt !== null ? completedAt - s.task.arrivalTime : null;
    const rejected = s.finalStatus === 'failed' && s.validationRejected;
    return {
      id: s.task.id,
      index: s.task.index,
      arrivalTime: s.task.arrivalTime,
      deadline: s.task.deadline,
      priority: s.task.priority,
      flexible: s.task.flexible,
      category: s.task.category,
      tokens: s.task.tokens,
      status,
      completedAt,
      onTime: completedAt !== null && completedAt <= s.task.deadline,
      failedAttempts: s.failedAttempts,
      validationFailures: s.validationFailures,
      executionCompleted: s.executionSucceeded,
      validated: status === 'completed' && s.validated,
      rejected,
      consumedTokens: s.consumedPrepaid + s.consumedOverflow,
      remainingTokens: s.remaining,
      retryTokens: s.retryTokens,
      waitingBuckets,
      firstExecutionPeriod: s.firstExecution,
    };
  });

  const taskCount = outcomes.length;
  let completedTasks = 0;
  let onTimeCompleted = 0;
  let recoveredTasks = 0;
  let failedTasksEver = 0;
  let permanentlyFailedTasks = 0;
  let deferredTasks = 0;
  let executionCompletedTasks = 0;
  let validatedOutputs = 0;
  let rejectedOutputs = 0;
  let firstAttemptAccepted = 0;
  let usefulValidatedTokens = 0;

  const totalPrepaidUsed = buckets.reduce((a, b) => a + b.prepaidUsed, 0);
  const totalOverflowTokens = buckets.reduce((a, b) => a + b.overflowTokens, 0);
  const totalUnusedPrepaid = buckets.reduce((a, b) => a + b.unusedPrepaid, 0);
  const overflowCost = totalOverflowTokens * pricePerToken;
  const consumedTokens = totalPrepaidUsed + totalOverflowTokens;

  let waitingSum = 0;
  let priorityWeightedDelaySum = 0;
  for (const o of outcomes) {
    if (o.executionCompleted) executionCompletedTasks++;
    if (o.failedAttempts > 0) failedTasksEver++;
    if (o.rejected) rejectedOutputs++;
    if (o.status === 'deferred') deferredTasks++;
    if (o.status === 'failed') permanentlyFailedTasks++;
    if (o.validated) {
      validatedOutputs++;
      usefulValidatedTokens += o.tokens;
    }
    if (o.status === 'completed' && o.completedAt !== null) {
      completedTasks++;
      if (o.onTime) onTimeCompleted++;
      if (o.failedAttempts > 0) recoveredTasks++;
      else if (o.validationFailures === 0) firstAttemptAccepted++;
      const delay = o.completedAt - o.arrivalTime;
      waitingSum += delay;
      priorityWeightedDelaySum += delay * priorityFactor(o.priority);
    } else {
      // Unserved work must not improve the delay objective by dropping out.
      priorityWeightedDelaySum += (P - o.arrivalTime) * priorityFactor(o.priority);
    }
  }
  const meanWaitingBuckets = completedTasks > 0 ? waitingSum / completedTasks : null;

  const judgedOutputs = validatedOutputs + rejectedOutputs;
  const totalEstimatedCost = config.prepaidFixedCost + overflowCost;
  const retryExpenditure = (failureOverflowTokens + validationRejectedOverflowTokens) * pricePerToken;
  const rejectedOutputExpenditure = validationRejectedOverflowTokens * pricePerToken;

  const metrics: Metrics = {
    taskCount,
    totalDemandTokens: scenario.totalDemandTokens,
    consumedTokens,
    prepaidUsed: totalPrepaidUsed,
    overflowTokens: totalOverflowTokens,
    unusedPrepaid: totalUnusedPrepaid,
    totalPrepaidAvailable: scenario.totalAvailable,
    prepaidFixedCost: config.prepaidFixedCost,
    overflowPricePerMillion: config.overflowPricePerMillion,
    overflowCost,
    totalEstimatedCost,
    capacityUtilization: scenario.totalAvailable > 0 ? totalPrepaidUsed / scenario.totalAvailable : 0,
    completionRate: taskCount > 0 ? completedTasks / taskCount : 0,
    completedTasks,
    onTimeCompleted,
    deadlineViolations: taskCount - onTimeCompleted,
    deadlineCompliance: taskCount > 0 ? onTimeCompleted / taskCount : 0,
    meanWaitingBuckets,
    meanWaitingHours: meanWaitingBuckets !== null ? meanWaitingBuckets * config.bucketHours : null,
    meanPriorityWeightedDelay: taskCount > 0 ? priorityWeightedDelaySum / taskCount : 0,
    retryTokens: totalRetryTokens,
    retryOverheadRatio: consumedTokens > 0 ? totalRetryTokens / consumedTokens : 0,
    totalFailures,
    failedTasksEver,
    recoveredTasks,
    permanentlyFailedTasks,
    deferredTasks,
    failureRecoveryRate: failedTasksEver > 0 ? recoveredTasks / failedTasksEver : null,
    failureAdditionalOverflowCost: failureOverflowTokens * pricePerToken,
    peakOverflowTokens: buckets.reduce((m, b) => Math.max(m, b.overflowTokens), 0),
    peakUnusedPrepaid: buckets.reduce((m, b) => Math.max(m, b.unusedPrepaid), 0),
    computeTimeMs,
    validationMode: validation.enabled,
    validationFailureRate: validation.enabled ? validation.failureRate : 0,
    validationRejectionEvents: totalValidationFailures,
    executionCompletedTasks,
    validatedOutputs,
    rejectedOutputs,
    unresolvedOutputs: deferredTasks,
    firstAttemptAccepted,
    firstAttemptAcceptanceRate: taskCount > 0 ? firstAttemptAccepted / taskCount : null,
    finalAcceptanceRate: judgedOutputs > 0 ? validatedOutputs / judgedOutputs : null,
    deadlineAdjustedAcceptedRate: taskCount > 0 ? onTimeCompleted / taskCount : null,
    retryExpenditure,
    repeatAttemptOverflowTokens,
    validationRejectedOverflowTokens,
    repeatAttemptExpenditure: repeatAttemptOverflowTokens * pricePerToken,
    rejectedOutputExpenditure,
    usefulValidatedTokens,
    costPerCompletedTask: completedTasks > 0 ? totalEstimatedCost / completedTasks : null,
    costPerValidatedOutput: validatedOutputs > 0 ? totalEstimatedCost / validatedOutputs : null,
  };

  const info = algorithmInfo(policy.id);
  const meta: AlgorithmMeta = {
    candidatesEvaluated: 1,
    bestCandidateIndex: 0,
    localSearchImprovement: 0,
    notes: [info.description],
  };

  return {
    metrics,
    buckets,
    schedule,
    outcomes,
    meta,
    rescue: {
      enabled: rescueEnabled,
      tokens: rescueTokens,
      tasksMoved: rescueTaskIds.length,
      byPeriod: rescueByPeriod.slice(0, P),
      entries: rescueEntries,
    },
    ...(policyDecisions && policyDecisions.length > 0 ? { decisions: policyDecisions } : {}),
  };
}

/** Attach objective, compute time and optionally strip heavy detail arrays. */
export function finalizeResult(
  scenario: Scenario,
  algorithm: AlgorithmId,
  output: SimulationOutput,
  weights: ObjectiveWeights,
  computeTimeMs: number,
  includeDetails: boolean,
  includeOutcomes = false,
  legacyV2 = false,
): AlgorithmResult {
  const metrics: Metrics = { ...output.metrics, computeTimeMs };
  const objective = computeObjective(
    scenario,
    metrics,
    weights,
    output.meta.candidatesEvaluated,
    output.meta.candidatesEvaluated > 1 ? output.meta.candidatesEvaluated : 1,
    legacyV2,
  );
  return {
    algorithm,
    label: algorithmInfo(algorithm).label,
    metrics,
    buckets: output.buckets,
    objective,
    meta: output.meta,
    ...(includeDetails ? { schedule: output.schedule } : {}),
    ...(includeDetails || includeOutcomes ? { taskOutcomes: output.outcomes } : {}),
    ...(output.rescue?.enabled ? { rescue: output.rescue } : {}),
    ...(output.decisions?.length ? { decisions: output.decisions } : {}),
  };
}
