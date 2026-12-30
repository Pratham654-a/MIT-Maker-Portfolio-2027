import { describe, expect, it } from 'vitest';
import { aggregate, createBenchmarkRunner, pairedDifferenceStats, runBenchmark, seedBlock, tCritical95 } from '../src/engine/benchmark';
import { matchedService } from '../src/engine/finance';
import { buildRecommendation, OBJECTIVE_IDS } from '../src/engine/recommendation';
import { buildRescueReport } from '../src/engine/rescue';
import { buildScenario, rescueExample } from '../src/engine/scenarioBuild';
import { runAlgorithm } from '../src/engine/scheduler/algorithms';
import { ALGORITHMS, DEFAULT_OBJECTIVE_WEIGHTS as weights } from '../src/engine/scheduler/model';
import { buildFinancialFairness, projectMonthlyCosts } from '../src/engine/sensitivity';
import { benchmarkSummaryCsv } from '../src/engine/export';

const sample = rescueExample();
const config = { ...sample.config, taskCount: 25 };
const request = { config, events: [], seeds: [11, 12, 13] };

describe('online decisions and retry attribution', () => {
  it('keeps the first dispatch invariant to future arrivals and unannounced capacity shocks', () => {
    const later = { ...sample.tasks[0]!, id: 'later', index: 2, arrivalTime: 1, tokens: 100000 };
    const changed = buildScenario(sample.config, [...sample.tasks, later], [
      ...sample.events, { type: 'resource-exhaustion', id: 'later', startPeriod: 1, endPeriod: 2, magnitude: 1 },
    ]);
    for (const scenario of [sample, changed]) {
      const r = runAlgorithm('pcads', scenario);
      expect(r.decisions?.filter(x => x.period === 0)).toEqual(
        runAlgorithm('pcads', sample).decisions?.filter(x => x.period === 0));
      expect(r.buckets[0]?.prepaidUsed).toBe(40);
    }
  });

  it('reserves for competing work and falls back to a split under pressure', () => {
    const tasks = [0, 1, 2].map(index => ({ ...sample.tasks[0]!, id: String(index), index }));
    const scenario = buildScenario(sample.config, tasks, sample.events);
    const r = runAlgorithm('pcads', scenario);
    expect(r.buckets[0]?.prepaidUsed).toBe(100);
    expect(r.metrics.completedTasks).toBe(3);
    expect(r.decisions?.some(d => d.action === 'defer')).toBe(false);
  });

  it('uses identical execution and validation draws for different completion buckets', () => {
    for (let seed = 1; seed <= 30; seed++) {
      const task = { ...sample.tasks[0]!, failureProbability: 0.4 };
      const results = [0, 1].map(arrivalTime => runAlgorithm('fcfs', buildScenario(
        { ...sample.config, seed, retryLimit: 0, validationFailureRate: 0.5, validationRetryLimit: 0 },
        [{ ...task, arrivalTime }], [])));
      expect(results[0]!.taskOutcomes![0]!.completedAt ?? 0).toBe(0);
      expect(matchedService(results[0]!.taskOutcomes, results[1]!.taskOutcomes)).toBe(false);
      for (const k of ['totalFailures', 'validationRejectionEvents', 'completedTasks'] as const) {
        expect(results[0]!.metrics[k]).toBe(results[1]!.metrics[k]);
      }
    }
  });

  it('charges each attempt once across failure, rejection and exhaustion even in compact mode', () => {
    const scenario = buildScenario({ ...config, totalCapacity: 0, prepaidFixedCost: 5, overflowPricePerMillion: 1e6,
      validationFailureRate: 1, validationRetryLimit: 1, validationRetryBackoff: 1, retryLimit: 1 },
    [sample.tasks[1]!], [{ type: 'temporary-failure', id: 'initial', startPeriod: 0, endPeriod: 0, magnitude: 1 }]);
    for (const { id } of ALGORITHMS) {
      const detailed = runAlgorithm(id, scenario);
      const compact = runAlgorithm(id, scenario, { includeDetails: false });
      expect(detailed.schedule?.map(e => [e.attempt, e.period])).toEqual([[1, 0], [2, 1], [3, 2]]);
      expect(compact.schedule).toBeUndefined();
      expect(compact.taskOutcomes).toBeUndefined();
      expect({ ...detailed.metrics, computeTimeMs: 0 }).toEqual({ ...compact.metrics, computeTimeMs: 0 });
      expect(compact.metrics).toMatchObject({ totalEstimatedCost: 125, repeatAttemptExpenditure: 80,
        rejectedOutputExpenditure: 80, failureAdditionalOverflowCost: 40, rejectedOutputs: 1,
        costPerValidatedOutput: null, consumedTokens: 120, usefulValidatedTokens: 0 });
      expect(compact.objective.components.overflowCost).toBe(3);
    }
  });

  it('distinguishes a shift in prepaid usage from actual overflow avoided', () => {
    const compare = (scenario: typeof sample) => buildRescueReport({ scenario, algorithm: 'pcads', weights });
    expect(compare(sample).expenditure.rescueOverflowDelta).toBe(0);
    const shock = buildScenario(sample.config, sample.tasks, [...sample.events,
      { type: 'resource-exhaustion', id: 'shock', startPeriod: 1, endPeriod: 2, magnitude: 1 }]);
    const report = compare(shock);
    expect(report.capacity).toMatchObject({ recoveredCapacity: 60, netExpiredReductionByRescue: 60 });
    expect(report.expenditure.rescueOverflowDelta).toBe(60);
    expect(report.expenditure.rescueSpendDelta).toBeCloseTo(60 * sample.config.overflowPricePerMillion / 1e6, 12);
  });
});

describe('matched evidence', () => {
  it('keeps full objective precision and provides explicit replay of six-decimal scoring', () => {
    const r = runAlgorithm('fcfs', sample);
    const total = Object.values(r.objective.weighted).reduce((a, b) => a + b, 0) /
      Object.values(r.objective.weights).reduce((a, b) => a + b, 0);
    expect(r.objective.total).toBeCloseTo(total, 14);
    expect(runAlgorithm('fcfs', sample, { legacyV2: true }).objective.total).toBeCloseTo(Number(total.toFixed(6)), 12);
  });

  it('shows all tied cost candidates and no tie for an isolated winner', () => {
    const scenario = buildScenario(config, null, []);
    const benchmark = runBenchmark(request);
    const recommend = () => buildRecommendation({ scenario, benchmark, objective: 'minimise-expenditure' });
    const tied = recommend();
    expect(tied.isTie).toBe(true);
    expect(tied.alternatives.filter(a => a.tieWithTop)).toHaveLength(tied.tiedWith.length + 1);
    for (const a of benchmark.algorithms) {
      if (a.algorithm !== 'fcfs') a.perSeed.forEach(r => { r.totalCostSavings = -1; });
    }
    const unique = recommend();
    expect(unique.recommendedAlgorithm).toBe('fcfs');
    expect(unique.isTie).toBe(false);
    expect(unique.alternatives.some(a => a.tieWithTop)).toBe(false);
    benchmark.engineVersion = 'earlier';
    expect(recommend().retrospective).toBe(false);
  });

  it('rejects equal counts with different accepted identities or on-time status', () => {
    const outcomes = runAlgorithm('fcfs', sample).taskOutcomes!;
    expect(matchedService(outcomes, outcomes)).toBe(true);
    expect(matchedService([], [])).toBe(false);
    for (const change of [{ id: 'other' }, { validated: false }, { onTime: false }]) {
      expect(matchedService(outcomes, [{ ...outcomes[0]!, ...change }, outcomes[1]!])).toBe(false);
    }
    const counts = { completedTasks: 2, validatedOutputs: 2, completionRate: 1, totalEstimatedCost: 10, costPerCompletedTask: 5 };
    expect(buildFinancialFairness(counts, counts, 'USD', false).rawSavingsEstablished).toBe(false);
    expect(projectMonthlyCosts(9, 10, 7).annualisedSavings).toBe(-84);
  });

  it('uses the sample distribution, including degenerate and insufficient samples', () => {
    expect(tCritical95(49)).toBeCloseTo(2.009575, 5);
    expect(tCritical95(99)).toBeCloseTo(1.984217, 5);
    expect(aggregate([4])?.std).toBeNull();
    expect(pairedDifferenceStats([NaN, 4])).toMatchObject({ n: 1, standardError: null, ci95Lower: null });
    expect(pairedDifferenceStats([0.1, 0.1, 0.1])).toMatchObject({ std: 0, intervalExcludesZero: false });
    expect(pairedDifferenceStats([-2, 0, 2, 5])).toMatchObject({ median: 1, positives: 2, ties: 1, negatives: 1 });
  });

  it('bounds seed counts, isolates holdout IDs and runs 600 compact empty workloads', () => {
    const seeds = seedBlock(100);
    expect(seedBlock(100, true).some(s => seeds.includes(s))).toBe(false);
    expect(() => createBenchmarkRunner({ ...request, seeds: [...seeds, 1] })).toThrow(RangeError);
    const result = runBenchmark({ ...request, seeds, customTasks: [], config: { ...config, overflowPricePerMillion: 0, prepaidFixedCost: 0 } });
    expect(result.totalRuns).toBe(600);
    expect(result.algorithms.every(a => a.pairedStatistics?.pairs === 100 &&
      a.pairedStatistics.costSavings?.ties === 100 && !a.pairedStatistics.comparableSavings)).toBe(true);
  });

  it('keeps only whole blocks when cancelled during a seed and never recommends the partial result', () => {
    const runner = createBenchmarkRunner(request);
    for (let i = 0; i < 8; i++) runner.step();
    runner.cancel();
    expect(runner.step().done).toBe(true);
    const benchmark = runner.result();
    expect(benchmark.seeds).toEqual(request.seeds.slice(0, 1));
    expect(benchmark.plannedRuns).toBe(request.seeds.length * 6);
    expect(benchmark.totalRuns).toBe(8);
    expect(benchmark.algorithms.every(a => a.pairedStatistics?.pairs === 1)).toBe(true);
    expect(buildRecommendation({ scenario: buildScenario(config, null, []), benchmark, objective: 'balanced' }).retrospective).toBe(false);
  });

  it('reports matched deltas and signed results with consistent ties for every objective', () => {
    const scenario = buildScenario(config, null, []);
    const benchmark = runBenchmark(request);
    expect(benchmarkSummaryCsv(benchmark)).toContain('matchedPairs');
    for (const a of benchmark.algorithms) {
      expect(a.pairedStatistics?.comparableSavings?.n ?? 0).toBe(a.perSeed.filter(r => r.comparableService).length);
      expect(a.pairedStatistics?.completedDelta?.n).toBe(3);
      expect(a.pairedStatistics?.onTimeDelta?.n).toBe(3);
    }
    for (const objective of OBJECTIVE_IDS) {
      for (const b of [benchmark, null]) {
        const r = buildRecommendation({ scenario, objective, benchmark: b });
        expect(r.alternatives).toHaveLength(ALGORITHMS.length);
        expect(r.isTie).toBe(r.tiedWith.length > 0);
        for (const a of r.alternatives) {
          expect(a.tieWithTop).toBe(r.isTie && (a.algorithm === r.recommendedAlgorithm || r.tiedWith.includes(a.algorithm)));
          if (a.algorithm === r.recommendedAlgorithm || a.tieWithTop) expect(a.eligible).toBe(true);
        }
      }
    }
  });

  it('selects minimum spend among eligible candidates and excludes an apparent bargain below the guardrail', () => {
    const scenario = buildScenario(config, null, []);
    const benchmark = runBenchmark(request);
    const edf = benchmark.algorithms.find(a => a.algorithm === 'edf')!;
    edf.perSeed.forEach(r => { r.totalCostSavings = 100; });
    edf.aggregates.completionRate!.mean = 0;
    const result = buildRecommendation({ scenario, objective: 'minimise-expenditure', benchmark });
    expect(result.alternatives.find(a => a.algorithm === 'edf')?.eligible).toBe(false);
    const eligible = result.alternatives.filter(a => a.eligible);
    expect(eligible[0]?.algorithm).toBe(result.recommendedAlgorithm);
    expect(eligible[0]?.benchmark?.meanTotalCostSavings).toBe(Math.max(...eligible.map(a => a.benchmark!.meanTotalCostSavings)));
  });
});
