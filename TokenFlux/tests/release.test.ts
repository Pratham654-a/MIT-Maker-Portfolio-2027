import { describe, expect, it } from 'vitest';
import { createBenchmarkRunner, runBenchmark } from '../src/engine/benchmark';
import { parseScenarioJson } from '../src/engine/export';
import { buildRecommendation } from '../src/engine/recommendation';
import { buildRescueReport } from '../src/engine/rescue';
import { buildScenario, rescueExample } from '../src/engine/scenarioBuild';
import { materializeScenario } from '../src/engine/scenarios';
import { runAlgorithm } from '../src/engine/scheduler/algorithms';
import { atomicCost, buildAtomicReferenceScenario, solveAtomicExact } from '../src/engine/scheduler/exact';
import { ALGORITHMS, DEFAULT_OBJECTIVE_WEIGHTS as weights } from '../src/engine/scheduler/model';
import { buildDecisionTraces } from '../src/engine/traces';
import { validateJsonText, validationRuleResultsToCsv } from '../src/engine/validation';
import { generateCapacity, parseWorkloadFile, tasksToJson } from '../src/engine/workload';
import { LEGACY_STORAGE_KEY, MIGRATION_BACKUP_KEY, readPersistedWithMigration } from '../src/engine/storage';

describe('same-session release checks', () => {
  it('never creates extra tokens through per-bucket rounding', () => {
    const { config } = rescueExample();
    for (const totalCapacity of [0, 1, 6, 12, 25, 1001]) {
      for (const periods of [3, 10, 48]) {
        const buckets = generateCapacity({ ...config, totalCapacity, periods });
        expect(buckets.reduce((sum, b) => sum + b.capacity, 0)).toBe(totalCapacity);
        expect(buckets.every(b => b.capacity >= 0)).toBe(true);
      }
    }
  });
  it('keeps legacy data intact but does not duplicate prompt text into the new keys', () => {
    const legacy = JSON.stringify({ theme: 'light', tokenOptimiser: { promptText: 'marker' }, promptStats: { originalText: 'marker' } });
    const data = new Map([[LEGACY_STORAGE_KEY, legacy]]);
    const result = readPersistedWithMigration({
      getItem: k => data.get(k) ?? null, setItem: (k,v) => data.set(k,v), removeItem: k => data.delete(k),
    });
    expect(data.get(LEGACY_STORAGE_KEY)).toBe(legacy);
    expect(data.get(MIGRATION_BACKUP_KEY)).not.toContain('marker');
    expect(result.raw).toContain('light');
    expect(result.raw).not.toContain('marker');
  });
  it('preserves every missing branch and skips optional-only checks without reporting a pass', () => {
    const r = validateJsonText('{"g":[{"a":[{"x":0},{}]},{"a":[]},{},{"a":null}]}', [
      { id: 'r', type: 'required-field', path: 'g[*].a[*].x' },
    ]);
    expect(r.summary).toMatchObject({ totalChecks: 5, failedChecks: 4, checkPassRate: 0.2 });
    const skipped = validateJsonText('{"age":null}', [{ id: 'age', type: 'numeric-range', path: 'age', min: 1 }]);
    expect(skipped.summary).toMatchObject({ skippedRules: 1, passedRules: 0, rulePassRate: null, checkPassRate: null });
    expect(skipped.reviewStatus).toBe('not-run');
  });

  it('rejects partial aggregates and ambiguous pairs, counting each keyword once', () => {
    const r = validateJsonText('{"a":[{"x":1},{},{"x":2}],"total":3,"s":"abc"}', [
      { id: 'sum', type: 'computed-field', path: 'total', operation: 'sum', operands: [{ path: 'a[*].x' }] },
      { id: 'pair', type: 'field-comparison', path: 'total', comparePath: 'a[*].x', operator: 'greater-than' },
      { id: 'words', label: '  =test', type: 'required-keyword', path: 's', keywords: ['abc', 'xyz'] },
    ]);
    expect(r.summary).toMatchObject({ failedRules: 3, totalChecks: 4, passedChecks: 1 });
    expect(validationRuleResultsToCsv(r)).toContain("'=test");
    expect(validateJsonText('{"x":"ab"}', [{ id: 'p', type: 'pattern', path: 'x', pattern: '(a|aa)+$' }]).summary.failedRules).toBe(1);
  });

  it('round trips exported tasks and rejects malformed imports without defaulting null to bucket zero', () => {
    const { tasks, config } = rescueExample();
    expect(parseWorkloadFile('tasks.json', tasksToJson(tasks), 3).tasks).toEqual(tasks);
    expect(parseWorkloadFile('tasks.json', '[{"arrival":null,"tokens":20,"deadline":1}]', 3).ok).toBe(false);
    expect(parseScenarioJson(JSON.stringify({ workload: { ...config, validationFailureRate: {} } })).ok).toBe(false);
  });

  it('counts exactly 60 gross tokens and zero net reduction in the example', () => {
    const scenario = rescueExample();
    const report = buildRescueReport({ scenario, algorithm: 'pcads', weights });
    expect(report.capacity).toMatchObject({ recoveredCapacity: 60, netExpiredReductionByRescue: 0 });
    expect(report.verification.checks.every((c) => c.ok)).toBe(true);
    expect(runAlgorithm('edf', scenario, { rescueExpiring: true }).rescue?.tokens).toBe(0);
  });

  it('charges an actual retry once and excludes failed attempts from useful tokens', () => {
    const { config, tasks } = rescueExample();
    const scenario = buildScenario({ ...config, totalCapacity: 0, prepaidFixedCost: 3, overflowPricePerMillion: 1e6 },
      [tasks[1]!, { ...tasks[0]!, arrivalTime: 2 }], [
        { id: 'fail', type: 'temporary-failure', startPeriod: 0, endPeriod: 0, magnitude: 1 },
      ]);
    const r = runAlgorithm('pcads', scenario);
    expect(r.buckets[0]?.pendingEnd).toBe(1);
    expect(r.metrics).toMatchObject({ completedTasks: 2, usefulValidatedTokens: 190, consumedTokens: 230,
      repeatAttemptExpenditure: 40, failureAdditionalOverflowCost: 40, totalEstimatedCost: 233 });
    expect(r.schedule?.map(e => e.period)).toEqual([0, 1, 2]);
  });

  it('traces unresolved validation backoff without inventing an accepted retry', () => {
    const scenario = rescueExample();
    const result = runAlgorithm('pcads', scenario, { validation: { failureRate: 1, retryLimit: 1, retryBackoffBuckets: 4 } });
    const traces = buildDecisionTraces({ scenario, result }).traces;
    expect(traces).toHaveLength(2);
    for (const t of traces) {
      expect(t.attempts).toBe(1);
      expect(t.observed.join(' ')).not.toContain('a later retry was accepted');
      expect(t.reasons).not.toContain('insufficient-available-capacity');
    }
  });

  it('bounds exact enumeration and charges out-of-window assignments as violations', () => {
    const s = buildAtomicReferenceScenario();
    expect(() => solveAtomicExact({ ...s, periods: 7 })).toThrow(RangeError);
    expect(atomicCost(s, s.tasks.map(t => t.deadline + 1)).violations).toBe(s.tasks.length);
  });

  it('uses matched complete seed blocks and falls back when validation assumptions change', () => {
    const config = { ...rescueExample().config, taskCount: 25 };
    const request = { config, weights, events: [], seeds: [1, -1, 2] };
    const benchmark = runBenchmark(request);
    expect(benchmark.seeds).toEqual([1, 2]);
    const scenario = buildScenario(config, null, []);
    const input = { scenario, benchmark, objective: 'balanced' as const, weights };
    const original = buildRecommendation(input);
    expect(original.mode).toBe('retrospective-benchmark');
    benchmark.algorithms.forEach((a, i) => { a.meanComputeTimeMs = 1000 * i; });
    expect(buildRecommendation(input).recommendedAlgorithm).toBe(original.recommendedAlgorithm);
    const changed = buildScenario({ ...config, validationFailureRate: 0.2 }, null, []);
    expect(buildRecommendation({ ...input, scenario: changed }).mode).not.toBe('retrospective-benchmark');
    const runner = createBenchmarkRunner(request);
    for (let i = 0; i <= ALGORITHMS.length; i++) runner.step();
    runner.cancel();
    runner.step();
    const partial = runner.result();
    expect(partial.pairedStatistics?.seedCount).toBe(1);
    expect(partial.algorithms.every(a => a.perSeed.length === 1)).toBe(true);
    expect(buildRecommendation({ ...input, benchmark: partial }).mode).not.toBe('retrospective-benchmark');
  });

  it.each(ALGORITHMS)('reconciles $id on simultaneous validation and execution failures', ({ id }) => {
    const exp = materializeScenario('validation-retry-heavy');
    const s = buildScenario({ ...exp.workload, taskCount: 231, failureRate: 0.23 }, null, exp.events);
    const r = runAlgorithm(id, s, { rescueExpiring: true });
    const m = r.metrics;
    expect(m.completedTasks + m.deferredTasks + m.permanentlyFailedTasks).toBe(231);
    expect(m.totalPrepaidAvailable).toBe(m.prepaidUsed + m.unusedPrepaid);
    expect(m.consumedTokens).toBe(m.prepaidUsed + m.overflowTokens);
    expect(m.totalEstimatedCost).toBeCloseTo(s.config.prepaidFixedCost + m.overflowTokens * s.config.overflowPricePerMillion / 1e6, 10);
    const totals = new Map<string, number>();
    for (const e of r.schedule!) totals.set(e.taskId, (totals.get(e.taskId) ?? 0) + e.tokens);
    for (const o of r.taskOutcomes!) {
      const attempted = (o.failedAttempts + o.validationFailures) * o.tokens;
      const partial = o.status === 'failed' ? 0 : o.tokens - o.remainingTokens;
      expect(totals.get(o.id) ?? 0).toBe(attempted + partial);
    }
  });
});
