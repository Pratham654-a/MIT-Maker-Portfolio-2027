import { clamp } from '../rng';
import {
  computeObjective,
  effectiveFailureProbability,
  pcadsWeightsFromObjective,
  priorityFactor,
  sanitizeWeights,
  type AlgorithmId,
  type AlgorithmResult,
  type ObjectiveWeights,
  type PcadsScoringWeights,
  type PolicyDecision,
  type Scenario,
  type ValidationSimulationOptions,
} from './model';
import {
  DEFAULT_POLICY_PARAMS,
  finalizeResult,
  simulatePolicy,
  type Policy,
  type PolicyContext,
  type PolicyParams,
  type SimTaskState,
} from './simulate';

function now(): number {
  return typeof performance !== 'undefined' && typeof performance.now === 'function' ? performance.now() : Date.now();
}

function byIndex(a: SimTaskState, b: SimTaskState): number {
  return a.task.index - b.task.index;
}

function createFcfsPolicy(): Policy {
  return {
    id: 'fcfs',
    params: { ...DEFAULT_POLICY_PARAMS },
    order: (pending) =>
      [...pending].sort((a, b) => a.task.arrivalTime - b.task.arrivalTime || byIndex(a, b)),
    overflowLimit: (task, ctx) => (task.task.deadline <= ctx.period ? Number.POSITIVE_INFINITY : 0),
  };
}

function createEdfPolicy(): Policy {
  return {
    id: 'edf',
    params: { ...DEFAULT_POLICY_PARAMS },
    order: (pending) =>
      [...pending].sort(
        (a, b) =>
          a.task.deadline - b.task.deadline ||
          a.task.arrivalTime - b.task.arrivalTime ||
          b.task.priority - a.task.priority ||
          byIndex(a, b),
      ),
    overflowLimit: (task, ctx) => (task.task.deadline <= ctx.period ? Number.POSITIVE_INFINITY : 0),
  };
}

function createPriorityGreedyPolicy(): Policy {
  return {
    id: 'priority-greedy',
    params: { ...DEFAULT_POLICY_PARAMS },
    order: (pending) =>
      [...pending].sort(
        (a, b) =>
          b.task.priority - a.task.priority ||
          a.task.deadline - b.task.deadline ||
          a.task.arrivalTime - b.task.arrivalTime ||
          byIndex(a, b),
      ),
    overflowLimit: (task, ctx) => {
      if (task.task.deadline <= ctx.period) return Number.POSITIVE_INFINITY;
      // Urgent work may use overflow in the last bucket before its deadline.
      if (task.task.priority >= 4 && task.task.deadline - ctx.period <= 1) return Number.POSITIVE_INFINITY;
      return 0;
    },
  };
}

function createBestFitPolicy(): Policy {
  return {
    id: 'best-fit',
    params: { ...DEFAULT_POLICY_PARAMS },
    order: (pending, ctx) =>
      [...pending].sort((a, b) => {
        const aDue = a.task.deadline <= ctx.period ? 1 : 0;
        const bDue = b.task.deadline <= ctx.period ? 1 : 0;
        if (aDue !== bDue) return bDue - aDue;
        // Prefer tasks whose remaining demand fits in the current bucket's capacity.
        const aFit = a.remaining <= ctx.prepaidAvailable ? 0 : 1;
        const bFit = b.remaining <= ctx.prepaidAvailable ? 0 : 1;
        if (aFit !== bFit) return aFit - bFit;
        // Required token rate: remaining demand per remaining bucket until deadline.
        const aRate = a.remaining / (Math.max(0, a.task.deadline - ctx.period) + 1);
        const bRate = b.remaining / (Math.max(0, b.task.deadline - ctx.period) + 1);
        if (aRate !== bRate) return bRate - aRate;
        return (
          a.task.deadline - b.task.deadline ||
          b.task.priority - a.task.priority ||
          byIndex(a, b)
        );
      }),
    overflowLimit: (task, ctx) => (task.task.deadline <= ctx.period ? Number.POSITIVE_INFINITY : 0),
  };
}

export function baseParamsFromWeights(weightsInput: ObjectiveWeights): PolicyParams {
  const w = sanitizeWeights(weightsInput);
  return {
    urgency: clamp(0.6 + 0.35 * w.deadlineViolations, 0.2, 4),
    priority: clamp(0.5 + 0.6 * w.priorityDelay, 0.2, 4),
    size: clamp(0.3 + 0.5 * w.completionRate, 0.1, 3),
    overflowSlack: clamp(Math.round(w.deadlineViolations * 1.67), 0, 6),
    deadlineHorizon: 2,
  };
}

/** Six deterministic parameter candidates explored by the bounded local search. */
export function buildCandidateParams(base: PolicyParams): PolicyParams[] {
  return [
    { ...base },
    { ...base, urgency: base.urgency * 1.6 },
    { ...base, priority: base.priority * 1.7, urgency: base.urgency * 0.5 },
    { ...base, size: base.size * 2.2, priority: base.priority * 0.5 },
    { ...base, overflowSlack: 0 },
    { ...base, overflowSlack: base.overflowSlack + 2, deadlineHorizon: base.deadlineHorizon + 2, urgency: base.urgency * 1.3 },
  ];
}

function multiObjectiveScore(state: SimTaskState, ctx: PolicyContext): number {
  const { period, scenario, weights, params } = ctx;
  const task = state.task;
  const slack = task.deadline - period;
  const pf = priorityFactor(task.priority);
  if (slack <= 0) {
    // Due or overdue tasks must come first: nearest/earliest deadline, then priority.
    return 1e9 + (1 / (1 + Math.abs(slack) + task.deadline * 0.01)) * 1000 + pf * 10;
  }
  const horizon = Math.max(1, params.deadlineHorizon);
  const risk = slack <= horizon ? 1 / (slack + 1) : 0;
  const urgencyTerm = params.urgency * weights.deadlineViolations * pf * risk * 5;
  const nearDeadlineTerm = params.urgency * weights.deadlineViolations * (1 / (slack + 1)) * 1.2;
  const priorityTerm = params.priority * weights.priorityDelay * pf * (1 / (slack + 1)) * 3;
  const meanRef = Math.max(1, scenario.config.meanTokens * 4);
  const fitFactor = state.remaining <= ctx.prepaidAvailable ? 1 : 0.2;
  const sizeTerm = params.size * weights.completionRate * fitFactor * (1 / (1 + state.remaining / meanRef)) * 2;
  const nonFlexTerm = (task.flexible ? 0 : 0.35) * weights.completionRate;
  const effectiveWeight = weights.deadlineViolations * pf;
  const overflowTerm = effectiveWeight > weights.overflowCost * 2.5 && task.priority >= 4 ? 0.25 : 0;
  return urgencyTerm + nearDeadlineTerm + priorityTerm + sizeTerm + nonFlexTerm + overflowTerm;
}

/** Expected tokens of one further attempt. Execution and validation failures
 * are mutually exclusive. No random draw or future event is inspected. */
function expectedRetry(state: SimTaskState, ctx: PolicyContext, horizon = ctx.scenario.config.periods - ctx.period - 1): number {
  const p = effectiveFailureProbability(ctx.scenario, state.task, ctx.period);
  const execDelay = Math.min(4, 2 ** state.failedAttempts);
  const validationDelay = clamp(ctx.validationBackoff * 2 ** state.validationFailures, 1, 8);
  const execution = state.failedAttempts < ctx.scenario.config.retryLimit && execDelay <= horizon ? p : 0;
  const validation = state.validationFailures < ctx.validationRetryLimit && validationDelay <= horizon
    ? (1 - p) * ctx.validationRisk : 0;
  return state.task.tokens * (execution + validation);
}

function retryUrgency(state: SimTaskState, ctx: PolicyContext, retry: number): number {
  // Give a risky attempt room for backoff. Limit the bonus to avoid starvation.
  const slack = state.task.deadline - ctx.period;
  if (slack <= 0) return 0;
  const exposure = retry / Math.max(1, state.task.tokens);
  return (exposure + (state.attempts > 0 ? 1 : 0)) / slack;
}

function createMultiObjectivePolicy(params: PolicyParams, retryAware = false): Policy {
  return {
    id: 'multi-objective',
    params,
    order: (pending, ctx) => {
      const scored = pending.map((state) => ({ state, score: multiObjectiveScore(state, ctx) +
        (retryAware ? ctx.weights.deadlineViolations * retryUrgency(state, ctx, expectedRetry(state, ctx)) : 0) }));
      scored.sort((a, b) => b.score - a.score || a.state.task.deadline - b.state.task.deadline || byIndex(a.state, b.state));
      return scored.map((s) => s.state);
    },
    overflowLimit: (state, ctx) => {
      const task = state.task;
      const slack = task.deadline - ctx.period;
      if (slack <= 0) return Number.POSITIVE_INFINITY;
      if (task.priority >= 4 && slack <= ctx.params.overflowSlack) {
        const pf = priorityFactor(task.priority);
        // Use overflow early only when the weighted deadline penalty dominates overflow cost.
        if (ctx.weights.deadlineViolations * pf > ctx.weights.overflowCost * 2.5) return Number.POSITIVE_INFINITY;
      }
      return 0;
    },
  };
}

const MAX_TRACE_DECISIONS = 4000;

/** Frozen v2 heuristic for replay only. */
function createLegacyPcadsPolicy(objective: ObjectiveWeights, override?: Partial<PcadsScoringWeights>): Policy {
  const w = pcadsWeightsFromObjective(objective, override);
  const decisions: PolicyDecision[] = [];
  const log = (d: PolicyDecision): void => {
    if (decisions.length < MAX_TRACE_DECISIONS) decisions.push(d);
  };

  const capacityWindow = (scenario: Scenario, from: number, to: number): number => {
    let sum = 0;
    const lo = Math.max(0, from);
    const hi = Math.min(scenario.config.periods - 1, to);
    for (let t = lo; t <= hi; t++) sum += scenario.buckets[t]?.available ?? 0;
    return sum;
  };

  const scoreAt = (state: SimTaskState, ctx: PolicyContext, delay: number): number => {
    const task = state.task;
    const start = ctx.period + delay;
    const slackAtStart = task.deadline - start;
    if (slackAtStart < 0) return 10;
    const horizonEnd = Math.min(task.deadline, start + Math.max(1, w.horizonBuckets) - 1);
    const windowAvail = capacityWindow(ctx.scenario, start, horizonEnd);
    const availableNow = delay === 0 ? ctx.prepaidAvailable : windowAvail;
    const remaining = Math.max(1, state.remaining);
    const deficit = clamp((state.remaining - availableNow) / remaining, 0, 1);
    // Deadline risk rises as slack shrinks; also penalise deferrals that leave
    // insufficient known capacity between the deferral bucket and the deadline.
    const remainingAfterStart = capacityWindow(ctx.scenario, start, task.deadline);
    const infeasible = state.remaining > remainingAfterStart ? 1 : 0;
    const deadlineRisk = clamp(1 / (slackAtStart + 1), 0, 1) * 0.75 + infeasible * 0.25;
    const waitNorm = delay === 0
      ? 0
      : clamp(delay / Math.max(1, w.horizonBuckets), 0, 1) * 0.6 + clamp(delay / Math.max(1, ctx.scenario.config.periods), 0, 1) * 0.4;
    // Known, already-arrived work contending for capacity in each window.
    const contention = clamp(ctx.pendingTokens / Math.max(1, availableNow), 0, 1);
    const retryRisk = (1 - (1 - task.failureProbability) * (1 - ctx.validationRisk)) / (slackAtStart + 1);
    const quality = delay === 0 ? 0 : clamp(delay / Math.max(1, w.horizonBuckets), 0, 1) * (task.flexible ? 0.5 : 1);
    return (
      w.overflowCost * deficit +
      w.deadlineRisk * deadlineRisk +
      w.waitingTime * waitNorm +
      w.futureContention * contention +
      w.retryExposure * retryRisk +
      w.serviceQuality * quality
    );
  };

  return {
    id: 'pcads',
    params: { ...DEFAULT_POLICY_PARAMS, deadlineHorizon: w.horizonBuckets },
    decisions,
    order: (pending, ctx) =>
      [...pending].sort((a, b) => {
        const aDue = a.task.deadline <= ctx.period ? 1 : 0;
        const bDue = b.task.deadline <= ctx.period ? 1 : 0;
        if (aDue !== bDue) return bDue - aDue;
        const aSlack = a.task.deadline - ctx.period;
        const bSlack = b.task.deadline - ctx.period;
        // Higher priority-density (priority weight / slack) first; ties deterministic.
        const aDensity = priorityFactor(a.task.priority) / Math.max(1, aSlack + 1);
        const bDensity = priorityFactor(b.task.priority) / Math.max(1, bSlack + 1);
        if (aDensity !== bDensity) return bDensity - aDensity;
        return a.task.deadline - b.task.deadline || b.task.priority - a.task.priority || byIndex(a, b);
      }),
    bucketTokenLimit: (state, ctx) => {
      const task = state.task;
      const slack = task.deadline - ctx.period;
      const eligible =
        task.flexible &&
        task.priority < 4 &&
        task.arrivalTime <= ctx.period &&
        slack >= 2 &&
        state.deferrals < w.maxDeferralsPerTask &&
        state.attemptTokens === 0 &&
        state.validationFailures === 0 &&
        state.firstExecution === null;
      if (!eligible) return Number.POSITIVE_INFINITY;
      const immediate = scoreAt(state, ctx, 0);
      let bestDelay = 0;
      let bestScore = immediate;
      const maxDelay = Math.min(w.horizonBuckets, slack - 1);
      for (let d = 1; d <= maxDelay; d++) {
        const s = scoreAt(state, ctx, d);
        if (s < bestScore - 1e-12) {
          bestScore = s;
          bestDelay = d;
        }
      }
      // Deterministic hysteresis avoids needless deferral on ties.
      if (bestDelay > 0 && bestScore + 0.05 < immediate) {
        log({
          period: ctx.period,
          taskId: task.id,
          action: 'defer',
          reason: `Deferred to bucket ${ctx.period + 1} for reassessment. Best projected bucket ${ctx.period + bestDelay} scores ${bestScore.toFixed(3)} versus ${immediate.toFixed(3)} now. Rescue can use remaining prepaid tokens sooner.`,
          alternative: `Execute now (score ${immediate.toFixed(3)}).`,
          deferUntil: ctx.period + 1,
        });
        return 0;
      }
      return Number.POSITIVE_INFINITY;
    },
    overflowLimit: (state, ctx) => {
      const task = state.task;
      const slack = task.deadline - ctx.period;
      if (slack <= 0) return Number.POSITIVE_INFINITY;
      if (task.priority >= 4 && slack <= 1) {
        const pf = priorityFactor(task.priority);
        if (ctx.weights.deadlineViolations * pf > ctx.weights.overflowCost * 2.5) return Number.POSITIVE_INFINITY;
      }
      return 0;
    },
    onAllocated: (state, ctx, prepaidTokens, overflowTokens) => {
      log({
        period: ctx.period,
        taskId: state.task.id,
        action: overflowTokens > 0 ? 'overflow' : 'execute',
        reason:
          overflowTokens > 0
            ? `Used ${overflowTokens} overflow token(s) because the deadline rule allowed it.`
            : `Used ${prepaidTokens} prepaid token(s) below policy constraints.`,
        prepaidTokens,
        overflowTokens,
      });
    },
  };
}

/** Online PCADS. A split is free in this simulator. Prefer a whole later
 * placement only when the backlog and an uncertainty buffer also fit.
 * Future baseAvailable is contractual. Future shocks are deliberately hidden. */
function createPcadsPolicy(objective: ObjectiveWeights, override?: Partial<PcadsScoringWeights>): Policy {
  const w = pcadsWeightsFromObjective(objective, override);
  const decisions: PolicyDecision[] = [];
  let mean = 0;
  let deviation = 0;
  let reserve = 0;
  return {
    id: 'pcads',
    params: { ...DEFAULT_POLICY_PARAMS, deadlineHorizon: w.horizonBuckets },
    decisions,
    order(pending, ctx) {
      const error = ctx.newDemand - mean;
      deviation = ctx.period === 0 ? 0 : 0.75 * deviation + 0.25 * Math.abs(error);
      mean = ctx.period === 0 ? ctx.newDemand : mean + 0.25 * error;
      let retryDemand = 0;
      const ranked = pending.map(state => {
        const retry = expectedRetry(state, ctx);
        retryDemand += retry;
        const slack = state.task.deadline - ctx.period;
        const pressure = (w.deadlineRisk + w.serviceQuality * priorityFactor(state.task.priority)
          + w.waitingTime * (ctx.period - state.task.arrivalTime)) / (1 + Math.max(0, slack));
        const score = pressure + w.retryExposure * retryUrgency(state, ctx, retry);
        // Protect due work, then urgent and in-progress work before flexible starts.
        const tier = slack <= 0 ? 0 : state.task.priority >= 4 ? 1 : state.attempts || state.attemptTokens ? 2 : 3;
        return { state, tier, score };
      });
      reserve = mean + w.futureContention * deviation + retryDemand;
      ranked.sort((a, b) => a.tier - b.tier || b.score - a.score ||
        a.state.task.deadline - b.state.task.deadline || byIndex(a.state, b.state));
      return ranked.map(x => x.state);
    },
    bucketTokenLimit(state, ctx) {
      const task = state.task;
      const slack = task.deadline - ctx.period;
      if (!task.flexible || task.priority >= 4 || slack < 2 || state.firstExecution !== null ||
          state.deferrals >= w.maxDeferralsPerTask || state.remaining <= ctx.prepaidAvailable) return Infinity;
      // Unallocated earlier deferrals remain in pendingTokens, so they cannot
      // independently claim the same headroom. Never reserve through a deadline.
      const end = Math.min(w.horizonBuckets, slack - 1);
      for (let d = 1; d <= end; d++) {
        const free = (ctx.scenario.buckets[ctx.period + d]?.baseAvailable ?? 0) - reserve - (ctx.retryQueue[ctx.period + d] ?? 0);
        if (free < ctx.pendingTokens) continue;
        const wait = w.waitingTime * d / w.horizonBuckets + w.deadlineRisk * d / (slack * (slack + 1 - d));
        const fragmentation = 1 - ctx.prepaidAvailable / state.remaining;
        if (wait > w.serviceQuality * fragmentation) break;
        if (decisions.length < MAX_TRACE_DECISIONS) decisions.push({
          period: ctx.period, taskId: task.id, action: 'defer', deferUntil: ctx.period + 1,
          reason: `Deferred to bucket ${ctx.period + 1} for reassessment. Bucket ${ctx.period + d} has ${Math.floor(free)} forecast spare tokens after reserving ${Math.ceil(reserve)}. Ready demand is ${ctx.pendingTokens}.`,
          alternative: 'Split now using expiring prepaid tokens.',
        });
        return 0;
      }
      return Infinity;
    },
    overflowLimit(state, ctx) {
      const slack = state.task.deadline - ctx.period;
      if (slack <= 0) return Infinity;
      if (slack !== 1 || state.task.priority < 4) return 0;
      const deficit = Math.max(0, state.remaining - ctx.prepaidAvailable);
      const rate = ctx.scenario.config.overflowPricePerMillion / 1e6;
      const marginalCost = deficit * rate;
      if (!marginalCost) return Infinity;
      const retry = expectedRetry(state, ctx, slack);
      const next = ctx.scenario.buckets[ctx.period + 1]?.baseAvailable ?? 0;
      const avoidable = Math.min(deficit, Math.max(0, next - reserve - (ctx.retryQueue[ctx.period + 1] ?? 0))) * rate;
      // Pay early only for a retry opportunity worth more than the estimated
      // avoidable spend. Both sides use the same per-token price.
      return w.retryExposure * retry * rate > w.overflowCost * avoidable ? deficit : 0;
    },
    onAllocated(state, ctx, prepaidTokens, overflowTokens) {
      if (decisions.length < MAX_TRACE_DECISIONS) decisions.push({
        period: ctx.period, taskId: state.task.id, action: overflowTokens ? 'overflow' : 'execute',
        prepaidTokens, overflowTokens,
        reason: overflowTokens ? (state.task.deadline <= ctx.period ? 'Deadline reached.' : 'Urgent retry opportunity or free overflow.')
          : 'Used available prepaid capacity.',
      });
    },
  };
}

export function createPolicy(
  algorithm: AlgorithmId,
  weights: ObjectiveWeights,
  pcadsWeights?: Partial<PcadsScoringWeights>,
): Policy {
  switch (algorithm) {
    case 'fcfs':
      return createFcfsPolicy();
    case 'edf':
      return createEdfPolicy();
    case 'priority-greedy':
      return createPriorityGreedyPolicy();
    case 'best-fit':
      return createBestFitPolicy();
    case 'multi-objective':
      return createMultiObjectivePolicy(baseParamsFromWeights(weights));
    case 'pcads':
      return createPcadsPolicy(weights, pcadsWeights);
  }
}

export interface RunOptions {
  includeDetails?: boolean;
  /** Compare task identities without retaining a schedule or decision log. */
  includeOutcomes?: boolean;
  /** Replay the original PCADS, search and bucket-keyed random streams. */
  legacyV2?: boolean;
  /** Apply the old decision rules with the new common random numbers for attribution. */
  legacyPolicy?: boolean;
  weights?: ObjectiveWeights;
  /** Enable the additive expiring-capacity rescue pass (off by default; preserves existing results). */
  rescueExpiring?: boolean;
  /** Optional PCADS scoring overrides (horizonBuckets, maxDeferralsPerTask, component weights). */
  pcadsWeights?: Partial<PcadsScoringWeights>;
  /** Optional simulated validation-retry mode (synthetic reliability rolls, distinct from the JSON validation engine). */
  validation?: ValidationSimulationOptions;
}

/**
 * Run one scheduling algorithm on a prepared scenario. Wall-clock execution time is
 * measured around the actual computation with performance.now().
 */
export function runAlgorithm(algorithm: AlgorithmId, scenario: Scenario, options: RunOptions = {}): AlgorithmResult {
  const weights = sanitizeWeights(options.weights);
  const includeDetails = options.includeDetails ?? true;
  const t0 = now();

  const legacyPolicy = options.legacyV2 || options.legacyPolicy;
  const simOptions = { legacyV2: options.legacyV2, compact: !includeDetails, rescueExpiring: options.rescueExpiring, validation: options.validation };

  if (algorithm === 'multi-objective') {
    const candidates = buildCandidateParams(baseParamsFromWeights(weights));
    let bestOutput: ReturnType<typeof simulatePolicy> | null = null;
    let bestScore = Number.POSITIVE_INFINITY;
    let bestIndex = 0;
    let baseScore = 0;
    for (let i = 0; i < candidates.length; i++) {
      const params = candidates[i]!;
      const output = simulatePolicy(scenario, createMultiObjectivePolicy(params, i === 4 && !legacyPolicy), weights, 0, simOptions);
      // Running all candidates has the same cost regardless of which wins.
      const score = computeObjective(scenario, output.metrics, weights, candidates.length, candidates.length, legacyPolicy).total;
      if (i === 0) baseScore = score;
      if (score < bestScore - 1e-12) {
        bestScore = score;
        bestOutput = output;
        bestIndex = i;
      }
    }
    const elapsed = now() - t0;
    const output = bestOutput ?? simulatePolicy(scenario, createMultiObjectivePolicy(candidates[0]!), weights, 0, simOptions);
    output.meta = {
      candidatesEvaluated: candidates.length,
      bestCandidateIndex: bestIndex,
      localSearchImprovement: baseScore - bestScore,
      notes: [
        'Retrospective selection over six completed simulations. Only the individual dispatch rules are online.',
        `Best candidate index: ${bestIndex} of ${candidates.length - 1} (0 = base parameters).`,
        'Heuristic only: no claim of global optimality.',
      ],
    };
    return finalizeResult(scenario, algorithm, output, weights, elapsed, includeDetails, options.includeOutcomes, options.legacyV2);
  }

  const policy = legacyPolicy && algorithm === 'pcads'
    ? createLegacyPcadsPolicy(weights, options.pcadsWeights)
    : createPolicy(algorithm, weights, options.pcadsWeights);
  const output = simulatePolicy(scenario, policy, weights, 0, simOptions);
  const elapsed = now() - t0;
  return finalizeResult(scenario, algorithm, output, weights, elapsed, includeDetails, options.includeOutcomes, options.legacyV2);
}
