import { describe, expect, it } from 'vitest';
import {
  ALGORITHMS,
  DEFAULT_OBJECTIVE_WEIGHTS,
  computeObjective,
  effectiveFailureProbability,
  prepareScenario,
  sanitizeEvents,
  type AlgorithmId,
  type FailureEvent,
  type ObjectiveWeights,
  type Scenario,
} from '../src/engine/scheduler/model';
import { runAlgorithm } from '../src/engine/scheduler/algorithms';
import { DEFAULT_WORKLOAD_CONFIG, generateCapacity, generateWorkload, sanitizeConfig, type Task, type WorkloadConfig } from '../src/engine/workload';
import { atomicCost, buildAtomicReferenceScenario, runAllAtomicHeuristics, solveAtomicExact, type AtomicScenario } from '../src/engine/scheduler/exact';

type TaskSeed = Partial<Task>;

function makeScenario(
  bucketAvailable: number[],
  tasks: TaskSeed[],
  configPatch: Partial<WorkloadConfig> = {},
  events: FailureEvent[] = [],
): Scenario {
  const periods = bucketAvailable.length;
  const config = sanitizeConfig({
    ...DEFAULT_WORKLOAD_CONFIG,
    periods,
    taskCount: tasks.length,
    failureRate: 0,
    retryLimit: 0,
    overflowPricePerMillion: 1_000_000, // 1 currency unit per overflow token
    prepaidFixedCost: 10,
    ...configPatch,
  });
  const baseCapacity = bucketAvailable.map((av, i) => ({ period: i, capacity: av, reserved: 0, prepaidAvailable: av }));
  const fullTasks: Task[] = tasks.map((t, i) => ({
    id: t.id ?? `T-${i + 1}`,
    index: i,
    arrivalTime: t.arrivalTime ?? 0,
    tokens: t.tokens ?? 100,
    priority: t.priority ?? 1,
    deadline: t.deadline ?? periods - 1,
    flexible: t.flexible ?? (t.priority ?? 1) < 4,
    category: t.category ?? 'Document processing',
    status: 'pending',
    retryCount: 0,
    failureProbability: t.failureProbability ?? config.failureRate,
  }));
  return prepareScenario(config, baseCapacity, fullTasks, sanitizeEvents(events, periods));
}

describe('hand-calculated scheduling examples', () => {
  it('FCFS: splits across buckets, then uses overflow only for the urgent task (hand example 1)', () => {
    const scenario = makeScenario([100, 100], [
      { id: 'A', arrivalTime: 0, tokens: 150, deadline: 0, priority: 1 },
      { id: 'B', arrivalTime: 0, tokens: 100, deadline: 1, priority: 1 },
    ]);
    const r = runAlgorithm('fcfs', scenario);
    expect(r.metrics.prepaidUsed).toBe(200);
    expect(r.metrics.overflowTokens).toBe(50);
    expect(r.metrics.unusedPrepaid).toBe(0);
    expect(r.metrics.overflowCost).toBe(50);
    expect(r.metrics.totalEstimatedCost).toBe(60); // fixed 10 + overflow 50
    expect(r.metrics.consumedTokens).toBe(250);
    expect(r.metrics.deadlineViolations).toBe(0);
    expect(r.metrics.completionRate).toBe(1);
    const a = r.taskOutcomes!.find((o) => o.id === 'A')!;
    expect(a).toMatchObject({ status: 'completed', completedAt: 0, onTime: true, consumedTokens: 150 });
    expect(r.schedule!.map((s) => [s.period, s.taskId, s.prepaidTokens, s.overflowTokens])).toEqual([
      [0, 'A', 100, 50],
      [1, 'B', 100, 0],
    ]);
  });

  it('EDF beats FCFS on the priority inversion example (hand example 2)', () => {
    const tasks: TaskSeed[] = [
      { id: 'A', arrivalTime: 0, tokens: 150, deadline: 1, priority: 1 }, // arrived first, long, flexible
      { id: 'B', arrivalTime: 0, tokens: 100, deadline: 0, priority: 5 }, // urgent, due now
    ];
    const scenario = makeScenario([100, 100], tasks);
    const fcfs = runAlgorithm('fcfs', scenario);
    const edf = runAlgorithm('edf', scenario);
    // FCFS spends 100 prepaid on A, then overflows 100 for B, then overflows? no: A finishes with 50 prepaid in bucket 1, leaving 50 unused.
    expect(fcfs.metrics.overflowTokens).toBe(100);
    expect(fcfs.metrics.unusedPrepaid).toBe(50);
    expect(fcfs.metrics.overflowCost).toBe(100);
    // EDF runs B in bucket 0 (prepaid 100), then A in bucket 1 (prepaid 100 + overflow 50).
    expect(edf.metrics.overflowTokens).toBe(50);
    expect(edf.metrics.unusedPrepaid).toBe(0);
    expect(edf.metrics.overflowCost).toBe(50);
    expect(edf.metrics.deadlineViolations).toBe(0);
    expect(edf.buckets[1]!.prepaidUsed).toBe(100);
    expect(runAlgorithm('edf', scenario).metrics.totalEstimatedCost).toBeLessThan(fcfs.metrics.totalEstimatedCost);
  });

  it('prepaid capacity expires at the end of each bucket and never carries over', () => {
    const scenario = makeScenario([100, 0], [{ id: 'A', arrivalTime: 1, tokens: 60, deadline: 1 }]);
    const r = runAlgorithm('fcfs', scenario);
    expect(r.buckets[0]!.unusedPrepaid).toBe(100);
    expect(r.buckets[0]!.prepaidUsed).toBe(0);
    expect(r.buckets[1]!.prepaidUsed).toBe(0);
    expect(r.buckets[1]!.overflowTokens).toBe(60);
    expect(r.metrics.unusedPrepaid).toBe(100);
    expect(r.metrics.overflowTokens).toBe(60);
  });

  it('handles zero capacity without negative usage (everything is explicit overflow)', () => {
    const scenario = makeScenario([0, 0], [
      { id: 'A', tokens: 50, deadline: 1 },
      { id: 'B', tokens: 30, deadline: 1 },
    ]);
    for (const info of ALGORITHMS) {
      const r = runAlgorithm(info.id, scenario);
      expect(r.metrics.prepaidUsed).toBe(0);
      expect(r.metrics.overflowTokens).toBe(80);
      expect(r.metrics.overflowCost).toBe(80);
      expect(r.metrics.completionRate).toBe(1);
      expect(r.buckets.every((b) => b.prepaidUsed >= 0 && b.unusedPrepaid >= 0 && b.prepaidUsed <= b.prepaidAvailable)).toBe(true);
    }
  });

  it('handles zero tasks and zero total capacity', () => {
    const scenario = makeScenario([0, 0, 0], []);
    for (const info of ALGORITHMS) {
      const r = runAlgorithm(info.id, scenario);
      expect(r.metrics.taskCount).toBe(0);
      expect(r.metrics.consumedTokens).toBe(0);
      expect(r.metrics.completionRate).toBe(0);
      expect(r.metrics.meanWaitingBuckets).toBeNull();
      expect(r.metrics.failureRecoveryRate).toBeNull();
      expect(r.metrics.overflowCost).toBe(0);
      expect(r.taskOutcomes).toEqual([]);
      expect(r.schedule).toEqual([]);
    }
  });

  it('charges overflow only in the deadline bucket for FCFS/EDF/best-fit when prepaid is exhausted', () => {
    const scenario = makeScenario([100, 100, 100], [
      { id: 'A', tokens: 450, arrivalTime: 0, deadline: 2 },
    ]);
    for (const id of ['fcfs', 'edf', 'best-fit'] as AlgorithmId[]) {
      const r = runAlgorithm(id, scenario);
      expect(r.metrics.prepaidUsed).toBe(300);
      expect(r.metrics.overflowTokens).toBe(150);
      expect(r.schedule!.filter((s) => s.overflowTokens > 0).every((s) => s.period === 2)).toBe(true);
      expect(r.metrics.completionRate).toBe(1);
      expect(r.metrics.deadlineViolations).toBe(0);
    }
  });
});

describe('failures and retries', () => {
  it('enforces the retry limit, accounts retry tokens, and marks permanent failures', () => {
    const scenario = makeScenario(
      [100, 100, 100, 100, 100],
      [{ id: 'A', tokens: 100, arrivalTime: 0, deadline: 4, failureProbability: 1 }],
      { failureRate: 1, retryLimit: 1 },
    );
    const r = runAlgorithm('fcfs', scenario);
    expect(r.metrics.totalFailures).toBe(2); // initial attempt + 1 retry, then stop
    expect(r.metrics.permanentlyFailedTasks).toBe(1);
    expect(r.metrics.completionRate).toBe(0);
    expect(r.metrics.consumedTokens).toBe(200);
    expect(r.metrics.prepaidUsed).toBe(200);
    expect(r.metrics.retryTokens).toBe(200); // both failed attempts' tokens count as failed-attempt overhead
    expect(r.metrics.deadlineViolations).toBe(1);
    const outcome = r.taskOutcomes![0]!;
    expect(outcome).toMatchObject({ status: 'failed', failedAttempts: 2, retryTokens: 200, consumedTokens: 200, onTime: false });
    expect(r.schedule!.filter((s) => s.taskId === 'A')).toHaveLength(2);
  });

  it('uses bounded exponential backoff and can defer a retry beyond the horizon', () => {
    const scenario = makeScenario(
      [100, 100],
      [{ id: 'A', tokens: 50, arrivalTime: 0, deadline: 1, failureProbability: 1 }],
      { failureRate: 1, retryLimit: 3 },
    );
    const r = runAlgorithm('fcfs', scenario);
    // attempt 1 at t=0 fails -> retry at t=1; attempt 2 at t=1 fails -> next retry at t=3 (outside horizon)
    expect(r.metrics.totalFailures).toBe(2);
    expect(r.metrics.deferredTasks).toBe(1);
    expect(r.metrics.permanentlyFailedTasks).toBe(0);
    expect(r.metrics.retryTokens).toBe(100);
    expect(r.metrics.completionRate).toBe(0);
    expect(r.taskOutcomes![0]).toMatchObject({ status: 'deferred', failedAttempts: 2, completedAt: null });
    const schedulePeriods = r.schedule!.map((s) => s.period);
    expect(schedulePeriods).toEqual([0, 1]);
  });

  it('recovers after a transient failure window and reports failure recovery rate', () => {
    // Base failure probability 0, but a temporary-failure window in bucket 0 (magnitude 1)
    // forces the first attempt to fail. The retry in bucket 1 succeeds.
    const scenario = makeScenario(
      [100, 100, 100],
      [{ id: 'A', tokens: 50, arrivalTime: 0, deadline: 2, failureProbability: 0 }],
      { failureRate: 0, retryLimit: 2 },
      [{ id: 'tf', type: 'temporary-failure', startPeriod: 0, endPeriod: 0, magnitude: 1 }],
    );
    const r = runAlgorithm('fcfs', scenario);
    expect(r.metrics.totalFailures).toBe(1);
    expect(r.metrics.failedTasksEver).toBe(1);
    expect(r.metrics.recoveredTasks).toBe(1);
    expect(r.metrics.permanentlyFailedTasks).toBe(0);
    expect(r.metrics.failureRecoveryRate).toBe(1);
    expect(r.metrics.retryTokens).toBe(50);
    expect(r.metrics.consumedTokens).toBe(100);
    expect(r.metrics.completionRate).toBe(1);
    expect(r.metrics.deadlineViolations).toBe(0);
    expect(r.taskOutcomes![0]).toMatchObject({ status: 'completed', completedAt: 1, failedAttempts: 1, retryTokens: 50, consumedTokens: 100 });
  });

  it('deterministic failure rolls depend on seed, task and attempt', () => {
    const c = sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG, taskCount: 300, failureRate: 0.25, retryLimit: 2 });
    const tasks = generateWorkload(c);
    const cap = generateCapacity(c);
    const s1 = prepareScenario({ ...c, seed: 111 }, cap, tasks, []);
    const s2 = prepareScenario({ ...c, seed: 222 }, cap, tasks, []);
    // Same task and bucket: per-task failure probabilities are identical across seeds, only rolls differ.
    expect(effectiveFailureProbability(s1, s1.tasks[0]!, 0)).toBe(effectiveFailureProbability(s2, s2.tasks[0]!, 0));
    const r1a = runAlgorithm('edf', s1).metrics;
    const r1b = runAlgorithm('edf', s1).metrics;
    const r2 = runAlgorithm('edf', s2).metrics;
    expect({ ...r1a, computeTimeMs: 0 }).toEqual({ ...r1b, computeTimeMs: 0 });
    expect(r1a.totalFailures).not.toBe(r2.totalFailures);
  });

  it('applies temporary-failure events to effective failure probability', () => {
    const scenario = makeScenario([100, 100, 100], [{ id: 'A', tokens: 10, arrivalTime: 0, deadline: 2, failureProbability: 0.2 }], {}, [
      { id: 'f', type: 'temporary-failure', startPeriod: 1, endPeriod: 1, magnitude: 0.5 },
    ]);
    const task = scenario.tasks[0]!;
    expect(effectiveFailureProbability(scenario, task, 0)).toBeCloseTo(0.2, 10);
    expect(effectiveFailureProbability(scenario, task, 1)).toBeCloseTo(1 - 0.8 * 0.5, 10);
    expect(effectiveFailureProbability(scenario, task, 2)).toBeCloseTo(0.2, 10);
  });
});

describe('scenario preparation: capacity and demand events', () => {
  it('reduces available capacity for capacity-reduction and resource-exhaustion windows', () => {
    const scenario = makeScenario([1000, 1000, 1000, 1000], [{ tokens: 10, deadline: 3 }], {}, [
      { id: 'e1', type: 'capacity-reduction', startPeriod: 1, endPeriod: 2, magnitude: 0.25 },
      { id: 'e2', type: 'resource-exhaustion', startPeriod: 3, endPeriod: 3, magnitude: 1 },
    ]);
    expect(scenario.buckets.map((b) => b.available)).toEqual([1000, 750, 750, 0]);
    expect(scenario.buckets[3]!.exhausted).toBe(true);
    expect(scenario.totalAvailable).toBe(2500);
  });

  it('scales demand of tasks arriving in a demand-spike window without mutating the input tasks', () => {
    const tasks: Task[] = [
      { id: 'A', index: 0, arrivalTime: 0, tokens: 100, priority: 2, deadline: 2, flexible: true, category: 'Summarisation', status: 'pending', retryCount: 0, failureProbability: 0 },
      { id: 'B', index: 1, arrivalTime: 1, tokens: 200, priority: 2, deadline: 2, flexible: true, category: 'Summarisation', status: 'pending', retryCount: 0, failureProbability: 0 },
    ];
    const config = sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG, periods: 3 });
    const base = [0, 1, 2].map((i) => ({ period: i, capacity: 1000, reserved: 0, prepaidAvailable: 1000 }));
    const scenario = prepareScenario(config, base, tasks, [{ id: 's', type: 'demand-spike', startPeriod: 1, endPeriod: 1, magnitude: 0.5 }]);
    expect(scenario.tasks[0]!.tokens).toBe(100);
    expect(scenario.tasks[1]!.tokens).toBe(300);
    expect(tasks[1]!.tokens).toBe(200); // input untouched
    expect(scenario.totalDemandTokens).toBe(400);
    expect(scenario.spikeAdjustedTaskCount).toBe(1);
  });

  it('clamps event windows and magnitudes safely', () => {
    const ev = sanitizeEvents(
      [
        { id: 'a', type: 'demand-spike', startPeriod: 9, endPeriod: -3, magnitude: 99 },
        { id: 'b', type: 'capacity-reduction', startPeriod: 2, endPeriod: 1, magnitude: -5 },
      ],
      4,
    );
    expect(ev[0]).toMatchObject({ startPeriod: 0, endPeriod: 3, magnitude: 3 });
    expect(ev[1]).toMatchObject({ startPeriod: 1, endPeriod: 2, magnitude: 0 });
  });
});

describe('invariants across all algorithms and randomized workloads', () => {
  const configs: Partial<WorkloadConfig>[] = [
    { seed: 11, taskCount: 150, periods: 8, totalCapacity: 180_000, meanTokens: 1400, failureRate: 0.08, retryLimit: 2, peakPeriods: [2, 3], urgentRatio: 0.2 },
    { seed: 22, taskCount: 220, periods: 6, totalCapacity: 120_000, meanTokens: 900, failureRate: 0, retryLimit: 0, peakPeriods: [], capacityDistribution: 'front-loaded', arrivalProfile: 'back-loaded' },
    { seed: 33, taskCount: 120, periods: 10, totalCapacity: 400_000, meanTokens: 1800, failureRate: 0.2, retryLimit: 3, urgentRatio: 0.35, flexRatio: 0.2, minDeadlineBuckets: 0, maxDeadlineBuckets: 5 },
    { seed: 44, taskCount: 60, periods: 5, totalCapacity: 40_000, meanTokens: 1600, failureRate: 0.05, retryLimit: 1, capacityDistribution: 'front-loaded', arrivalProfile: 'front-loaded' },
    { seed: 55, taskCount: 1, periods: 3, totalCapacity: 1000, meanTokens: 1200, failureRate: 0.5, retryLimit: 1 },
  ];

  for (const patch of configs) {
    it(`holds for config seed=${patch.seed} across all five algorithms`, () => {
      const c = sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG, ...patch });
      const tasks = generateWorkload(c);
      const cap = generateCapacity(c);
      const scenario = prepareScenario(c, cap, tasks, [
        { id: 'ev1', type: 'capacity-reduction', startPeriod: 1, endPeriod: 2, magnitude: 0.25 },
        { id: 'ev2', type: 'demand-spike', startPeriod: 3, endPeriod: 3, magnitude: 0.3 },
      ]);
      const weights: ObjectiveWeights = { ...DEFAULT_OBJECTIVE_WEIGHTS, priorityDelay: 1.3 };
      for (const info of ALGORITHMS) {
        const r = runAlgorithm(info.id, scenario, { weights });
        const m = r.metrics;
        const byId = new Map(scenario.tasks.map((t) => [t.id, t]));
        // No task executes before arrival or after the horizon.
        for (const entry of r.schedule!) {
          const task = byId.get(entry.taskId)!;
          expect(entry.period).toBeGreaterThanOrEqual(task.arrivalTime);
          expect(entry.period).toBeLessThan(c.periods);
          expect(entry.tokens).toBeGreaterThan(0);
          expect(entry.prepaidTokens + entry.overflowTokens).toBe(entry.tokens);
          expect(entry.prepaidTokens).toBeGreaterThanOrEqual(0);
          expect(entry.overflowTokens).toBeGreaterThanOrEqual(0);
        }
        // Capacity never negative; prepaid use never exceeds available; unused + used = available.
        for (const b of r.buckets) {
          expect(b.prepaidUsed).toBeGreaterThanOrEqual(0);
          expect(b.prepaidUsed).toBeLessThanOrEqual(b.prepaidAvailable);
          expect(b.unusedPrepaid).toBe(b.prepaidAvailable - b.prepaidUsed);
          expect(b.overflowTokens).toBeGreaterThanOrEqual(0);
          expect(b.scheduledTokens).toBe(b.prepaidUsed + b.overflowTokens);
        }
        expect(m.prepaidUsed + m.unusedPrepaid).toBe(m.totalPrepaidAvailable);
        expect(m.consumedTokens).toBe(m.prepaidUsed + m.overflowTokens);
        expect(m.totalEstimatedCost).toBeCloseTo(c.prepaidFixedCost + m.overflowTokens * (c.overflowPricePerMillion / 1e6), 8);
        expect(m.overflowCost).toBeCloseTo(m.overflowTokens * (c.overflowPricePerMillion / 1e6), 8);
        // Every task is present in outcomes; nothing silently discarded.
        expect(r.taskOutcomes).toHaveLength(scenario.tasks.length);
        expect(new Set(r.taskOutcomes!.map((o) => o.id)).size).toBe(scenario.tasks.length);
        expect(r.taskOutcomes!.reduce((a, o) => a + o.consumedTokens, 0)).toBe(m.consumedTokens);
        expect(m.completedTasks + m.permanentlyFailedTasks + m.deferredTasks).toBe(m.taskCount);
        expect(m.completionRate).toBeCloseTo(m.completedTasks / m.taskCount, 10);
        expect(m.onTimeCompleted + m.deadlineViolations).toBe(m.taskCount);
        expect(m.onTimeCompleted).toBeLessThanOrEqual(m.completedTasks);
        // Retries are bounded: no task can fail more than retryLimit + 1 times.
        for (const o of r.taskOutcomes!) {
          expect(o.failedAttempts).toBeLessThanOrEqual(c.retryLimit + 1);
          if (o.status === 'completed') expect(o.completedAt).not.toBeNull();
          if (o.status !== 'completed') expect(o.onTime).toBe(false);
          if (o.status === 'failed') expect(o.failedAttempts).toBe(c.retryLimit + 1);
        }
        expect(m.totalFailures).toBe(r.taskOutcomes!.reduce((a, o) => a + o.failedAttempts, 0));
        expect(m.retryTokens).toBe(r.taskOutcomes!.reduce((a, o) => a + o.retryTokens, 0));
        expect(m.totalFailures).toBeGreaterThanOrEqual(m.failedTasksEver);
        // Schedule totals reconcile with bucket totals.
        expect(r.schedule!.reduce((a, e) => a + e.prepaidTokens, 0)).toBe(m.prepaidUsed);
        expect(r.schedule!.reduce((a, e) => a + e.overflowTokens, 0)).toBe(m.overflowTokens);
        // Objective is finite and weighted average in sensible range.
        expect(Number.isFinite(r.objective.total)).toBe(true);
        expect(r.objective.total).toBeGreaterThanOrEqual(0);
        expect(r.metrics.computeTimeMs).toBeGreaterThanOrEqual(0);
      }
    });
  }

  it('produces identical results for identical inputs (determinism) and strips details when requested', () => {
    const c = sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG, seed: 909, taskCount: 200, failureRate: 0.1 });
    const tasks = generateWorkload(c);
    const scenario = prepareScenario(c, generateCapacity(c), tasks, []);
    for (const info of ALGORITHMS) {
      const a = runAlgorithm(info.id, scenario);
      const b = runAlgorithm(info.id, scenario, { includeDetails: false });
      expect({ ...a.metrics, computeTimeMs: 0 }).toEqual({ ...b.metrics, computeTimeMs: 0 });
      expect(a.objective).toEqual(b.objective);
      expect(b.schedule).toBeUndefined();
      expect(b.taskOutcomes).toBeUndefined();
      expect(b.buckets).toHaveLength(c.periods);
    }
  });

  it('the multi-objective bounded local search evaluates six candidates and never returns worse weighted objective than its base candidate', () => {
    const c = sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG, seed: 31415, taskCount: 250, failureRate: 0.07 });
    const scenario = prepareScenario(c, generateCapacity(c), generateWorkload(c), []);
    const r = runAlgorithm('multi-objective', scenario);
    expect(r.meta.candidatesEvaluated).toBe(6);
    expect(r.meta.bestCandidateIndex).toBeGreaterThanOrEqual(0);
    expect(r.meta.bestCandidateIndex).toBeLessThan(6);
    expect(r.meta.localSearchImprovement).toBeGreaterThanOrEqual(0);
    const recomputed = computeObjective(scenario, r.metrics, DEFAULT_OBJECTIVE_WEIGHTS, 6, 6.0000001);
    expect(r.objective.total).toBeCloseTo(recomputed.total, 5);
  });

  it('negative savings are reported honestly (an early-overflow policy can spend more than FCFS)', () => {
    // FCFS defers the urgent task until its deadline, using only prepaid capacity.
    // With a very high priority-delay weight, the multi-objective policy spends 50 units
    // of overflow early to finish the priority-5 task immediately.
    const weights: ObjectiveWeights = { ...DEFAULT_OBJECTIVE_WEIGHTS, deadlineViolations: 5, priorityDelay: 8, overflowCost: 0.01 };
    const scenario = makeScenario(
      [100, 100, 100],
      [
        { id: 'A', tokens: 150, arrivalTime: 0, deadline: 2, priority: 5 },
        { id: 'B', tokens: 60, arrivalTime: 0, deadline: 2, priority: 1 },
        { id: 'C', tokens: 30, arrivalTime: 1, deadline: 2, priority: 1 },
      ],
      {},
    );
    const fcfs = runAlgorithm('fcfs', scenario, { weights });
    const multi = runAlgorithm('multi-objective', scenario, { weights });
    expect(fcfs.metrics.overflowTokens).toBe(0);
    expect(fcfs.metrics.completionRate).toBe(1);
    expect(multi.metrics.overflowTokens).toBeGreaterThan(0);
    expect(multi.metrics.totalEstimatedCost).toBeGreaterThan(fcfs.metrics.totalEstimatedCost);
    const savings = fcfs.metrics.totalEstimatedCost - multi.metrics.totalEstimatedCost;
    expect(savings).toBeLessThan(0);
    expect(savings).toBeCloseTo(fcfs.metrics.overflowCost - multi.metrics.overflowCost, 10);
  });
});

describe('PCADS policy and validation-aware retry simulation (F4/F6)', () => {
  it('PCADS is registered with objective-derived weights and bounded deferral overrides', () => {
    const info = ALGORITHMS.find((a) => a.id === 'pcads')!;
    expect(info.short).toBe('PCADS');
    expect(info.description).toMatch(/never reads future/i);
    // Deterministic, bounded and never inspects future arrivals: identical scenario => identical decisions.
    const scenario = makeScenario([50, 200, 0], [{ id: 'A', arrivalTime: 0, tokens: 100, deadline: 2, priority: 1, flexible: true }]);
    const a = runAlgorithm('pcads', scenario);
    const b = runAlgorithm('pcads', scenario);
    expect(a.metrics).toMatchObject({
      completedTasks: 1,
      overflowTokens: 0,
      prepaidUsed: 100,
      taskCount: 1,
    });
    const { computeTimeMs: _aTime, ...stableA } = a.metrics;
    const { computeTimeMs: _bTime, ...stableB } = b.metrics;
    expect(stableA).toEqual(stableB);
    expect(a.taskOutcomes).toEqual(b.taskOutcomes);
    expect(a.buckets.map((x) => x.prepaidUsed)).toEqual([0, 100, 0]);
    expect(a.taskOutcomes![0]!.firstExecutionPeriod).toBe(1);
    expect(a.decisions && a.decisions.length).toBeGreaterThan(0);
    const defers = a.decisions!.filter((d) => d.action === 'defer');
    expect(defers.length).toBe(1);
    expect(defers[0]).toMatchObject({ period: 0, taskId: 'A', deferUntil: 1 });
    expect(defers[0]!.reason).toMatch(/Deferred to bucket 1/);
    expect(a.decisions!.some((d) => d.action === 'execute')).toBe(true);
  });

  it('PCADS respects starvation bounds, horizon overrides and non-flexible work', () => {
    const scenario = makeScenario([50, 200, 0], [{ id: 'A', arrivalTime: 0, tokens: 100, deadline: 2, priority: 1, flexible: true }]);
    const noDefer = runAlgorithm('pcads', scenario, { pcadsWeights: { maxDeferralsPerTask: 0 } });
    expect(noDefer.decisions?.some((d) => d.action === 'defer') ?? false).toBe(false);
    expect(noDefer.buckets.map((b) => b.prepaidUsed)).toEqual([50, 50, 0]);

    const shortHorizon = runAlgorithm('pcads', scenario, { pcadsWeights: { horizonBuckets: 1, maxDeferralsPerTask: 4 } });
    expect(shortHorizon.metrics.completedTasks).toBe(1);
    expect(shortHorizon.decisions?.filter((d) => d.action === 'defer').length ?? 0).toBeLessThanOrEqual(1);
    expect((shortHorizon.decisions?.length ?? 0)).toBeLessThanOrEqual(4000);

    const rigid = makeScenario([50, 200, 0], [{ id: 'R', arrivalTime: 0, tokens: 100, deadline: 2, priority: 1, flexible: false }]);
    const rigidResult = runAlgorithm('pcads', rigid);
    expect(rigidResult.decisions?.some((d) => d.action === 'defer') ?? false).toBe(false);

    // Deadline safety: deferrals never move readiness past the deadline bucket.
    for (const d of runAlgorithm('pcads', makeScenario([10, 10, 300, 10, 10, 10], [
      { id: 'F', arrivalTime: 0, tokens: 250, deadline: 5, priority: 1, flexible: true },
      { id: 'U', arrivalTime: 0, tokens: 40, deadline: 1, priority: 5, flexible: false },
    ])).decisions ?? []) {
      if (d.action === 'defer') expect(d.deferUntil!).toBeLessThanOrEqual(5);
    }
  });

  it('PCADS does not degrade the baseline hand example invariants across all algorithms', () => {
    const scenario = makeScenario([100, 100], [
      { id: 'A', arrivalTime: 0, tokens: 150, deadline: 0, priority: 1 },
      { id: 'B', arrivalTime: 0, tokens: 100, deadline: 1, priority: 1 },
    ]);
    const r = runAlgorithm('pcads', scenario);
    expect(r.metrics.deadlineViolations).toBe(0);
    expect(r.metrics.completionRate).toBe(1);
    expect(r.metrics.overflowTokens).toBeGreaterThanOrEqual(50);
    expect(r.metrics.prepaidUsed).toBeLessThanOrEqual(200);
    for (const b of r.buckets) {
      expect(b.prepaidUsed).toBeGreaterThanOrEqual(0);
      expect(b.prepaidUsed).toBeLessThanOrEqual(b.prepaidAvailable);
    }
  });

  it('validation simulation is off by default and preserves completed-output metrics', () => {
    const scenario = makeScenario([100, 100], [{ id: 'A', tokens: 50, deadline: 1 }]);
    const r = runAlgorithm('fcfs', scenario);
    expect(r.metrics.validationMode).toBe(false);
    expect(r.metrics.validationFailureRate).toBe(0);
    expect(r.metrics.executionCompletedTasks).toBe(1);
    expect(r.metrics.validatedOutputs).toBe(1);
    expect(r.metrics.rejectedOutputs).toBe(0);
    expect(r.metrics.unresolvedOutputs).toBe(0);
    expect(r.metrics.firstAttemptAccepted).toBe(1);
    expect(r.metrics.firstAttemptAcceptanceRate).toBe(1);
    expect(r.metrics.finalAcceptanceRate).toBe(1);
    expect(r.metrics.deadlineAdjustedAcceptedRate).toBe(1);
    expect(r.metrics.retryExpenditure).toBe(0);
    expect(r.metrics.rejectedOutputExpenditure).toBe(0);
    expect(r.metrics.usefulValidatedTokens).toBe(50);
    expect(r.metrics.costPerCompletedTask).toBeCloseTo(r.metrics.totalEstimatedCost, 12);
    expect(r.metrics.costPerValidatedOutput).toBeCloseTo(r.metrics.totalEstimatedCost, 12);
    expect(r.taskOutcomes![0]).toMatchObject({ executionCompleted: true, validated: true, rejected: false, validationFailures: 0 });
  });

  it('simulated validation rejection retries consume tokens again and report rejected output expenditure', () => {
    // Three buckets, zero prepaid, by the deadline bucket overflow is permitted.
    const scenario = makeScenario([0, 0, 0], [{ id: 'V', arrivalTime: 0, tokens: 50, deadline: 2, priority: 1 }]);
    const rejected = runAlgorithm('fcfs', scenario, {
      validation: { failureRate: 1, retryLimit: 0, retryBackoffBuckets: 1 },
    });
    expect(rejected.metrics.validationMode).toBe(true);
    expect(rejected.metrics.validationFailureRate).toBe(1);
    expect(rejected.metrics.completedTasks).toBe(0);
    expect(rejected.metrics.validatedOutputs).toBe(0);
    expect(rejected.metrics.rejectedOutputs).toBe(1);
    expect(rejected.metrics.executionCompletedTasks).toBe(1);
    expect(rejected.metrics.unresolvedOutputs).toBe(0);
    expect(rejected.metrics.firstAttemptAccepted).toBe(0);
    expect(rejected.metrics.firstAttemptAcceptanceRate).toBe(0);
    expect(rejected.metrics.finalAcceptanceRate).toBe(0);
    expect(rejected.metrics.deadlineAdjustedAcceptedRate).toBe(0);
    expect(rejected.metrics.rejectedOutputExpenditure).toBe(50); // $1 per token
    expect(rejected.metrics.retryExpenditure).toBe(50);
    expect(rejected.metrics.usefulValidatedTokens).toBe(0);
    expect(rejected.metrics.costPerCompletedTask).toBeNull();
    expect(rejected.metrics.costPerValidatedOutput).toBeNull();
    expect(rejected.taskOutcomes![0]).toMatchObject({ status: 'failed', validated: false, rejected: true, validationFailures: 1 });
    expect(rejected.decisions ?? []).toEqual([]); // FCFS does not emit decision traces

    const retried = runAlgorithm('fcfs', scenario, {
      validation: { failureRate: 1, retryLimit: 1, retryBackoffBuckets: 1 },
    });
    // First rejection at bucket 2 -> backoff moves retry to bucket 3, beyond the horizon:
    // the task remains unresolved (deferred) rather than falsely counted as completed.
    expect(retried.metrics.validationFailureRate).toBe(1);
    expect(retried.metrics.completedTasks).toBe(0);
    expect(retried.metrics.validatedOutputs).toBe(0);
    expect(retried.metrics.rejectedOutputs).toBe(0);
    expect(retried.metrics.unresolvedOutputs).toBe(1);
    expect(retried.metrics.firstAttemptAcceptanceRate).toBe(0);
    expect(retried.metrics.finalAcceptanceRate).toBeNull(); // no output reached a final judgement
    expect(retried.taskOutcomes![0]!.validationFailures).toBe(1);

    // With enough horizon, the retry runs and also rejects; both attempts are billed.
    const longScenario = makeScenario([0, 0, 0, 0, 0], [{ id: 'V', arrivalTime: 0, tokens: 50, deadline: 2, priority: 1 }]);
    const exhausted = runAlgorithm('fcfs', longScenario, {
      validation: { failureRate: 1, retryLimit: 1, retryBackoffBuckets: 1 },
    });
    expect(exhausted.metrics.rejectedOutputs).toBe(1);
    expect(exhausted.metrics.totalFailures).toBe(0); // execution itself never failed
    expect(exhausted.taskOutcomes![0]!.validationFailures).toBe(2);
    // Both rejected attempts are recorded as retried token consumption.
    expect(exhausted.taskOutcomes![0]!.retryTokens).toBe(100);
    expect(exhausted.metrics.retryTokens).toBe(100);
    expect(exhausted.metrics.overflowTokens).toBe(100);
    expect(exhausted.metrics.rejectedOutputExpenditure).toBe(100);
    expect(exhausted.metrics.consumedTokens).toBe(100);
  });

  it('validation simulation can accept outputs, is deterministic and is separate from execution failures', () => {
    const scenario = makeScenario(
      [100, 100, 100, 100],
      [
        { id: 'A', arrivalTime: 0, tokens: 50, deadline: 3 },
        { id: 'B', arrivalTime: 0, tokens: 50, deadline: 3 },
      ],
    );
    const opts = { validation: { failureRate: 0.5, retryLimit: 2, retryBackoffBuckets: 0 } };
    const r1 = runAlgorithm('edf', scenario, opts);
    const r2 = runAlgorithm('edf', scenario, opts);
    const { computeTimeMs: _t1, ...m1 } = r1.metrics;
    const { computeTimeMs: _t2, ...m2 } = r2.metrics;
    expect(m1).toEqual(m2);
    expect(r1.metrics.validationMode).toBe(true);
    expect(r1.metrics.executionCompletedTasks!).toBeGreaterThanOrEqual(r1.metrics.validatedOutputs!);
    expect(r1.metrics.validatedOutputs! + r1.metrics.rejectedOutputs! + r1.metrics.unresolvedOutputs!).toBeLessThanOrEqual(2);
    expect(r1.metrics.retryTokens).toBeGreaterThanOrEqual(0);
    expect(r1.metrics.failureAdditionalOverflowCost).toBe(0); // no execution failure configured
    expect(r1.metrics.totalFailures).toBe(0);
    if (r1.metrics.validatedOutputs! > 0) expect(r1.metrics.validatedOutputs).toBe(r1.metrics.completedTasks);
    expect(r1.metrics.retryExpenditure).toBe(r1.metrics.rejectedOutputExpenditure);

    const noop = runAlgorithm('edf', scenario, { validation: { enabled: true, failureRate: 0 } });
    expect(noop.metrics.validationMode).toBe(true);
    expect(noop.metrics.validationFailureRate).toBe(0);
    expect(noop.metrics.completedTasks).toBe(2);
    expect(noop.metrics.validatedOutputs).toBe(2);
    expect(noop.metrics.rejectedOutputs).toBe(0);
    expect(noop.metrics.finalAcceptanceRate).toBe(1);
  });

  it('PCADS traces validation retries and rejections when validation simulation is active', () => {
    const scenario = makeScenario([0, 0, 0, 0], [{ id: 'P', arrivalTime: 0, tokens: 20, deadline: 2, priority: 1 }]);
    const r = runAlgorithm('pcads', scenario, { validation: { failureRate: 1, retryLimit: 1, retryBackoffBuckets: 1 } });
    const actions = (r.decisions ?? []).map((d) => d.action);
    expect(actions).toContain('validate-reject');
    expect(actions).toContain('retry');
    expect(actions).toContain('fail');
    expect(r.metrics.rejectedOutputs).toBe(1);
    expect(r.metrics.retryExpenditure).toBe(40);
  });
});

describe('exact reference solver for the atomic model', () => {
  const exactScenario = (tasks: AtomicScenario['tasks'], capacities: number[], penalty = 1000): AtomicScenario => ({
    periods: capacities.length,
    bucketCapacity: capacities,
    tasks,
    overflowPricePerMillion: 1_000_000, // 1 per token
    violationPenalty: penalty,
    weights: DEFAULT_OBJECTIVE_WEIGHTS,
  });

  it('matches a hand-calculated optimum', () => {
    const scenario = exactScenario(
      [
        { id: 'A', arrival: 0, deadline: 0, tokens: 150, priority: 1 },
        { id: 'B', arrival: 0, deadline: 1, tokens: 100, priority: 1 },
        { id: 'C', arrival: 0, deadline: 1, tokens: 100, priority: 5 },
      ],
      [100, 100],
    );
    const exact = solveAtomicExact(scenario);
    expect(exact.optimal).toBe(true);
    expect(exact.violations).toBe(0);
    expect(exact.overflowTokens).toBe(150);
    expect(exact.cost).toBe(150);
    // Recomputing the reported assignment reproduces the cost.
    expect(atomicCost(scenario, exact.assignment).cost).toBeCloseTo(exact.cost, 10);
    for (const h of runAllAtomicHeuristics(scenario)) {
      expect(h.cost).toBeGreaterThanOrEqual(exact.cost - 1e-9);
    }
  });

  it('beats a suboptimal greedy heuristic on a knapsack-like case (exact 50 vs greedy 65)', () => {
    const scenario = exactScenario(
      [
        { id: 'A', arrival: 0, deadline: 0, tokens: 55, priority: 1 },
        { id: 'B', arrival: 0, deadline: 1, tokens: 30, priority: 1 },
        { id: 'C', arrival: 0, deadline: 1, tokens: 25, priority: 1 },
        { id: 'D', arrival: 0, deadline: 1, tokens: 20, priority: 1 },
        { id: 'E', arrival: 1, deadline: 1, tokens: 70, priority: 1 },
        { id: 'F', arrival: 1, deadline: 1, tokens: 50, priority: 1 },
      ],
      [100, 100],
    );
    const exact = solveAtomicExact(scenario);
    expect(exact.cost).toBe(50);
    const heuristics = runAllAtomicHeuristics(scenario);
    const edf = heuristics.find((h) => h.label === 'Atomic EDF greedy')!;
    expect(edf.cost).toBe(65);
    for (const h of heuristics) {
      expect(exact.cost).toBeLessThanOrEqual(h.cost + 1e-9);
    }
  });

  it('honours arrivals, deadlines and overflow accounting in every atomic solution', () => {
    for (const seed of [1, 2, 3, 7, 11, 19]) {
      const scenario = buildAtomicReferenceScenario(seed);
      const exact = solveAtomicExact(scenario);
      for (let i = 0; i < scenario.tasks.length; i++) {
        const t = exact.assignment[i];
        if (t !== null && t !== undefined) {
          expect(t).toBeGreaterThanOrEqual(scenario.tasks[i]!.arrival);
          expect(t).toBeLessThanOrEqual(scenario.tasks[i]!.deadline);
        }
      }
      expect(atomicCost(scenario, exact.assignment).cost).toBeCloseTo(exact.cost, 10);
      for (const h of runAllAtomicHeuristics(scenario)) {
        expect(exact.cost).toBeLessThanOrEqual(h.cost + 1e-9);
        expect(h.cost).toBeGreaterThanOrEqual(0);
      }
    }
  });

  it('handles an impossible-deadline task by leaving it unassigned at the penalty cost', () => {
    const scenario = exactScenario([{ id: 'X', arrival: 1, deadline: 1, tokens: 100, priority: 5 }], [0, 0], 250);
    const exact = solveAtomicExact(scenario);
    // Assigning to bucket 1 costs 100 overflow; the penalty is 250, so overflow is cheaper.
    expect(exact.violations).toBe(0);
    expect(exact.overflowTokens).toBe(100);
    expect(exact.cost).toBe(100);
    // With a smaller penalty (50), leaving the task unassigned is cheaper.
    const cheapPenalty = exactScenario([{ id: 'X', arrival: 1, deadline: 1, tokens: 100, priority: 5 }], [0, 0], 50);
    const exact2 = solveAtomicExact(cheapPenalty);
    expect(exact2.violations).toBe(1);
    expect(exact2.cost).toBe(50);
  });
});
