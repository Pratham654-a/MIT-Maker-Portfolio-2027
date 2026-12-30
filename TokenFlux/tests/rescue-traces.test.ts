import { describe, expect, it } from 'vitest';
import { runAlgorithm } from '../src/engine/scheduler/algorithms';
import { DEFAULT_OBJECTIVE_WEIGHTS, prepareScenario, sanitizeEvents, type AlgorithmId, type ObjectiveWeights, type Scenario } from '../src/engine/scheduler/model';
import { DEFAULT_WORKLOAD_CONFIG, generateCapacity, generateWorkload, sanitizeConfig, type Task, type WorkloadConfig } from '../src/engine/workload';
import { buildRescueReport, rescueReportToText } from '../src/engine/rescue';
import { buildDecisionTraces, decisionTracesToCsv, filterDecisionTraces } from '../src/engine/traces';

function makeScenario(
  bucketAvailable: number[],
  tasks: Partial<Task>[],
  configPatch: Partial<WorkloadConfig> = {},
): Scenario {
  const periods = bucketAvailable.length;
  const config = sanitizeConfig({
    ...DEFAULT_WORKLOAD_CONFIG,
    periods,
    taskCount: tasks.length,
    failureRate: 0,
    retryLimit: 0,
    overflowPricePerMillion: 1_000_000,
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
  return prepareScenario(config, baseCapacity, fullTasks, sanitizeEvents([], periods));
}

describe('capacity rescue analysis (F5)', () => {
  it('demonstrates genuine rescue when PCADS proactively defers flexible work into a later, larger bucket', () => {
    const scenario = makeScenario(
      [100, 500, 500],
      [
        { id: 'A', arrivalTime: 0, tokens: 150, deadline: 2, priority: 1, flexible: true },
        { id: 'B', arrivalTime: 0, tokens: 40, deadline: 0, priority: 5, flexible: false },
      ],
    );
    const before = runAlgorithm('pcads', scenario, { includeDetails: true });
    const after = runAlgorithm('pcads', scenario, { includeDetails: true, rescueExpiring: true });
    expect(after.rescue!.enabled).toBe(true);
    expect(after.rescue!.tokens).toBeGreaterThan(0);
    expect(before.rescue?.tokens ?? 0).toBe(0);
    // Rescue uses prepaid capacity only and never reduces the number of completed tasks.
    expect(after.metrics.prepaidUsed + after.metrics.overflowTokens).toBe(after.metrics.consumedTokens);
    expect(after.metrics.overflowTokens).toBeLessThanOrEqual(before.metrics.overflowTokens);
    expect(after.metrics.completedTasks).toBeGreaterThanOrEqual(before.metrics.completedTasks);
    const rescueEntries = (after.schedule ?? []).filter((e) => e.rescue);
    expect(rescueEntries.length).toBeGreaterThan(0);
    for (const e of rescueEntries) expect(e.overflowTokens).toBe(0);

    const report = buildRescueReport({ scenario, algorithm: 'pcads', weights: DEFAULT_OBJECTIVE_WEIGHTS });
    expect(report.capacity.recoveredCapacity).toBe(after.rescue!.tokens);
    expect(report.capacity.recoveredByRescue).toBe(after.rescue!.tokens);
    expect(report.tasks.rescuedTasksMoved).toBeGreaterThan(0);
    expect(report.tasks.rescuedTaskIds).toContain('A');
    for (const check of report.verification.checks) {
      expect(check.ok, `${check.name}: ${check.detail}`).toBe(true);
    }
    expect(report.verification.conservationOk).toBe(true);
    expect(report.verification.noOverflowAddedByRescue).toBe(true);
    expect(report.verification.noArtificialCapacity).toBe(true);
    expect(report.verification.noDoubleUse).toBe(true);
    expect(report.verification.noPreArrivalRescue).toBe(true);
    expect(report.verification.rescueWithinExpiredUnused).toBe(true);
    expect(report.eligibility.criteria.length).toBeGreaterThan(3);
    expect(report.periods.some((p) => p.recoveredTokens > 0)).toBe(true);
    expect(rescueReportToText(report)).toContain('Capacity rescue analysis');
  });

  it('reports honest zero-recovery for a greedy policy and explains why', () => {
    const scenario = makeScenario(
      [100, 100],
      [
        { id: 'A', arrivalTime: 0, tokens: 100, deadline: 1, priority: 1, flexible: true },
        { id: 'B', arrivalTime: 1, tokens: 50, deadline: 1, priority: 2, flexible: true },
      ],
    );
    const report = buildRescueReport({ scenario, algorithm: 'fcfs', weights: DEFAULT_OBJECTIVE_WEIGHTS });
    expect(report.capacity.recoveredCapacity).toBe(0);
    expect(report.tasks.rescuedTasksMoved).toBe(0);
    expect(report.verification.noDoubleUse).toBe(true);
    expect(report.verification.noOverflowAddedByRescue).toBe(true);
    expect(report.eligibility.explanation.length).toBeGreaterThan(20);
    expect(report.periods).toHaveLength(2);
    expect(report.periods.every((p) => p.recoveredTokens === 0)).toBe(true);
  });

  it('does not rescue non-flexible or urgent work', () => {
    const scenario = makeScenario(
      [100, 100],
      [
        { id: 'urgent', arrivalTime: 0, tokens: 80, deadline: 1, priority: 5, flexible: false },
        { id: 'flex', arrivalTime: 1, tokens: 100, deadline: 1, priority: 1, flexible: true },
      ],
    );
    const run = runAlgorithm('fcfs', scenario, { rescueExpiring: true, includeDetails: true });
    const rescueEntries = (run.schedule ?? []).filter((e) => e.rescue);
    expect(rescueEntries.every((e) => e.taskId !== 'urgent')).toBe(true);
    // flex arrives only in the last bucket, so it cannot be rescued before arrival.
    expect(rescueEntries.every((e) => e.period >= 1)).toBe(true);
  });
});

describe('decision traces and recorded policy decisions (F4/F5/F6)', () => {
  it('attaches recorded PCADS decisions, rescue facts and counterfactuals to task traces', () => {
    const scenario = makeScenario(
      [100, 500, 500],
      [
        { id: 'A', arrivalTime: 0, tokens: 150, deadline: 2, priority: 1, flexible: true },
        { id: 'B', arrivalTime: 0, tokens: 40, deadline: 0, priority: 5, flexible: false },
      ],
    );
    const baseline = runAlgorithm('fcfs', scenario, { includeDetails: true });
    const result = runAlgorithm('pcads', scenario, { includeDetails: true, rescueExpiring: true });
    const set = buildDecisionTraces({ scenario, result, baseline, maxTraces: 10, maxEntriesPerTask: 32 });
    expect(set.totalTasks).toBe(2);
    expect(set.includedTraces).toBe(2);
    expect(set.truncated).toBe(false);

    const traceA = set.traces.find((t) => t.taskId === 'A')!;
    expect(traceA.policy).toBe('pcads');
    expect(traceA.recordedDecisions.length).toBeGreaterThan(0);
    expect(traceA.recordedDecisions.some((d) => d.action === 'defer' || d.action === 'rescue' || d.action === 'execute')).toBe(true);
    expect(traceA.observed.join(' ')).toMatch(/rescue|prepaid/i);
    expect(traceA.rescueTokens).toBeGreaterThan(0);
    expect(traceA.counterfactual?.valid).toBe(true);
    expect(traceA.counterfactual?.baselineAlgorithm).toBe('fcfs');

    const csv = decisionTracesToCsv(set.traces);
    expect(csv.split('\r\n')[0]).toContain('"recordedDecisions"');
    expect(csv).toContain('B0:');
    expect(filterDecisionTraces(set.traces, { search: 'proactive deferral' }).length).toBeGreaterThan(0);
    expect(filterDecisionTraces(set.traces, { priority: 5 }).map((t) => t.taskId)).toEqual(['B']);
  });

  it('records validation rejection and retry decisions with bounded truncation', () => {
    const scenario = makeScenario(
      [1000, 1000, 1000, 1000],
      [{ id: 'V1', arrivalTime: 0, tokens: 100, deadline: 3, priority: 1, flexible: true }],
    );
    const result = runAlgorithm('pcads', scenario, {
      includeDetails: true,
      validation: { failureRate: 1, retryLimit: 1, retryBackoffBuckets: 1 },
    });
    const set = buildDecisionTraces({ scenario, result, maxTraces: 1, maxEntriesPerTask: 4 });
    expect(set.truncated).toBe(false);
    const trace = set.traces[0]!;
    expect(trace.recordedDecisions.some((d) => d.action === 'validate-reject')).toBe(true);
    expect(trace.recordedDecisions.some((d) => d.action === 'retry')).toBe(true);
    expect(trace.observed.join(' ')).toMatch(/validation/i);
    expect(trace.status).toBe('failed');

    const many = makeScenario(
      Array.from({ length: 4 }, () => 100),
      [
        { id: 'T1', arrivalTime: 0, tokens: 20, deadline: 3 },
        { id: 'T2', arrivalTime: 0, tokens: 20, deadline: 3 },
      ],
    );
    const r = runAlgorithm('edf', many, { includeDetails: true });
    const bounded = buildDecisionTraces({ scenario: many, result: r, maxTraces: 1 });
    expect(bounded.truncated).toBe(true);
    expect(bounded.includedTraces).toBe(1);
    expect(bounded.truncationNotice).toMatch(/first 1 of 2/);
  });

  it('keeps generated scenario presets well-formed including the classroom example', () => {
    // The 4-period teaching preset must generate valid tasks and a finite baseline outcome.
    const cfg = sanitizeConfig({
      ...DEFAULT_WORKLOAD_CONFIG,
      seed: 1010,
      taskCount: 40,
      periods: 4,
      bucketHours: 2,
      totalCapacity: 160_000,
      capacityDistribution: 'peak-weighted',
      peakPeriods: [1, 2],
      arrivalProfile: 'front-loaded',
      fixedUtilisation: 0.15,
      flexRatio: 0.55,
      urgentRatio: 0.1,
      minDeadlineBuckets: 0,
      maxDeadlineBuckets: 2,
      meanTokens: 2200,
      failureRate: 0,
      retryLimit: 0,
    });
    const tasks = generateWorkload(cfg);
    expect(tasks).toHaveLength(40);
    expect(tasks.every((t) => t.arrivalTime >= 0 && t.arrivalTime < 4 && t.deadline < 4)).toBe(true);
    const scenario = prepareScenario(cfg, generateCapacity(cfg), tasks, []);
    const weights: ObjectiveWeights = { ...DEFAULT_OBJECTIVE_WEIGHTS };
    const algorithms: AlgorithmId[] = ['fcfs', 'edf', 'priority-greedy', 'best-fit', 'multi-objective', 'pcads'];
    for (const id of algorithms) {
      const r = runAlgorithm(id, scenario, { weights });
      expect(Number.isFinite(r.metrics.totalEstimatedCost)).toBe(true);
      expect(r.metrics.completedTasks + r.metrics.deferredTasks + r.metrics.permanentlyFailedTasks).toBe(40);
    }
  });
});
