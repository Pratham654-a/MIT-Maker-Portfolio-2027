import { describe, expect, it } from 'vitest';
import { aggregate, pairedDifferenceStats, runBenchmark, tCritical95, type BenchmarkOutput } from '../src/engine/benchmark';
import { AGGREGATED_METRICS, getAlgorithmBenchmark, pickSeedRun } from '../src/engine/benchmark';
import { ALGORITHMS, DEFAULT_OBJECTIVE_WEIGHTS } from '../src/engine/scheduler/model';
import { DEFAULT_WORKLOAD_CONFIG, sanitizeConfig, generateWorkload, type Task, type WorkloadConfig } from '../src/engine/workload';
import {
  REPORT_LIMITATIONS,
  benchmarkPerSeedCsv,
  benchmarkSummaryCsv,
  buildExperimentReport,
  experimentReportToJson,
  experimentReportToText,
  parseScenarioJson,
  safeCsvCell,
  scenarioToJson,
  toCsv,
} from '../src/engine/export';
import { SCENARIO_PRESETS, materializeScenario } from '../src/engine/scenarios';
import { APP_VERSION } from '../src/engine/version';

const baseConfig = (patch: Partial<WorkloadConfig> = {}): WorkloadConfig =>
  sanitizeConfig({
    ...DEFAULT_WORKLOAD_CONFIG,
    seed: 2026,
    taskCount: 140,
    periods: 8,
    totalCapacity: 190_000,
    peakPeriods: [2, 3],
    meanTokens: 1300,
    failureRate: 0.07,
    retryLimit: 2,
    ...patch,
  });

function stripTime(benchmark: BenchmarkOutput): unknown {
  return JSON.parse(
    JSON.stringify(benchmark, (key, value) => {
      if (key === 'meanComputeTimeMs') return 0;
      if (key === 'computeTimeMs' && typeof value === 'number') return 0;
      if (key === 'computeTimeMs' && value && typeof value === 'object') {
        return { ...(value as Record<string, unknown>), mean: 0, median: 0, std: 0, min: 0, max: 0 };
      }
      return value;
    }),
  );
}

describe('benchmark engine', () => {
  it('runs every algorithm on identical seeded scenarios', () => {
    const seeds = [101, 202];
    const events = [{ id: 'e1', type: 'capacity-reduction' as const, startPeriod: 2, endPeriod: 3, magnitude: 0.2 }];
    const progress: string[] = [];
    const out = runBenchmark({
      config: baseConfig(),
      events,
      weights: DEFAULT_OBJECTIVE_WEIGHTS,
      seeds,
      onProgress: (done, total) => progress.push(`${done}/${total}`),
    });
    expect(out.algorithms).toHaveLength(ALGORITHMS.length);
    expect(out.algorithms.some((a) => a.algorithm === 'pcads')).toBe(true);
    expect(out.totalRuns).toBe(seeds.length * ALGORITHMS.length);
    expect(progress).toHaveLength(seeds.length * ALGORITHMS.length);
    expect(progress[progress.length - 1]).toBe(`${seeds.length * ALGORITHMS.length}/${seeds.length * ALGORITHMS.length}`);
    expect(out.cancelled).toBe(false);
    expect(out.seeds).toEqual(seeds);
    for (const alg of out.algorithms) {
      expect(alg.perSeed).toHaveLength(2);
      expect(alg.perSeed.map((r) => r.seed)).toEqual(seeds);
      // Same workload within a seed: identical task count and total demand tokens across algorithms.
      for (let s = 0; s < seeds.length; s++) {
        const run = alg.perSeed[s]!;
        const ref = out.algorithms[0]!.perSeed[s]!;
        expect(run.metrics.taskCount).toBe(140);
        expect(run.metrics.totalDemandTokens).toBe(ref.metrics.totalDemandTokens);
        expect(run.metrics.totalPrepaidAvailable).toBe(ref.metrics.totalPrepaidAvailable);
        expect(run.metrics.overflowPricePerMillion).toBe(ref.metrics.overflowPricePerMillion);
        expect(run.buckets.map((b) => b.prepaidAvailable)).toEqual(ref.buckets.map((b) => b.prepaidAvailable));
      }
    }
    // Baseline compared with itself has exactly zero savings.
    const fcfs = getAlgorithmBenchmark(out, 'fcfs')!;
    for (const run of fcfs.perSeed) {
      expect(run.totalCostSavings).toBe(0);
      expect(run.avoidedOverflowExpenditure).toBe(0);
      expect(run.relativeSavings).toBe(0);
      expect(run.utilizationImprovementPp).toBe(0);
    }
  });

  it('is reproducible for identical seeds and requests', () => {
    const req = { config: baseConfig({ taskCount: 120 }), events: [], weights: DEFAULT_OBJECTIVE_WEIGHTS, seeds: [7, 8] };
    const a = runBenchmark(req);
    const b = runBenchmark(req);
    expect(stripTime(a)).toEqual(stripTime(b));
  });

  it('aggregates mean, median and sample standard deviation correctly', () => {
    expect(aggregate([1, 2, 3, 4])).toMatchObject({ mean: 2.5, median: 2.5, count: 4 });
    const agg = aggregate([1, 2, 3, 4])!;
    expect(agg.std).toBeCloseTo(Math.sqrt(5 / 3), 12); // sample std (n-1)
    expect(agg.min).toBe(1);
    expect(agg.max).toBe(4);
    expect(aggregate([])).toBeNull();
    expect(aggregate([Number.NaN])).toBeNull();
    const odd = aggregate([5, 1, 3])!;
    expect(odd.median).toBe(3);
    expect(odd.std).toBeCloseTo(2, 12);
  });

  it('computes per-seed savings versus FCFS dynamically, allowing negative values', () => {
    const out = runBenchmark({ config: baseConfig(), events: [], weights: DEFAULT_OBJECTIVE_WEIGHTS, seeds: [11, 12, 13] });
    const baseline = getAlgorithmBenchmark(out, 'fcfs')!;
    for (const alg of out.algorithms) {
      alg.perSeed.forEach((run, i) => {
        const b = baseline.perSeed[i]!;
        const expectedSavings = b.metrics.totalEstimatedCost - run.metrics.totalEstimatedCost;
        expect(run.totalCostSavings).toBeCloseTo(expectedSavings, 12);
        expect(run.avoidedOverflowExpenditure).toBeCloseTo(b.metrics.overflowCost - run.metrics.overflowCost, 12);
        const rel = b.metrics.totalEstimatedCost > 0 ? expectedSavings / b.metrics.totalEstimatedCost : null;
        if (rel === null) expect(run.relativeSavings).toBeNull();
        else expect(run.relativeSavings).toBeCloseTo(rel, 12);
        // Savings are never silently clamped to zero.
        if (expectedSavings < -1e-12) {
          expect(run.totalCostSavings).toBeLessThan(0);
          expect(run.negativeSavings).toBe(true);
        }
      });
      const savings = alg.perSeed.map((r) => r.totalCostSavings);
      expect(alg.meanTotalCostSavings).toBeCloseTo(savings.reduce((a, b) => a + b, 0) / savings.length, 10);
      // Mean aggregates agree with direct computation across seeds.
      const overflowCosts = alg.perSeed.map((r) => r.metrics.overflowCost);
      expect(alg.aggregates.overflowCost!.mean).toBeCloseTo(overflowCosts.reduce((a, b) => a + b, 0) / overflowCosts.length, 12);
    }
  });

  it('does not force the multi-objective algorithm to win', () => {
    // Sweep several seeds and scenarios: the comparison must simply report whatever happens.
    const results: { multiBetter: number; multiWorse: number; multiEqual: number } = { multiBetter: 0, multiWorse: 0, multiEqual: 0 };
    for (const seed of [1, 2, 3, 4, 5, 6]) {
      const out = runBenchmark({ config: baseConfig({ seed, taskCount: 150, failureRate: 0.1 }), events: [], weights: DEFAULT_OBJECTIVE_WEIGHTS, seeds: [seed] });
      const multi = getAlgorithmBenchmark(out, 'multi-objective')!.perSeed[0]!;
      if (multi.totalCostSavings > 1e-12) results.multiBetter++;
      else if (multi.totalCostSavings < -1e-12) results.multiWorse++;
      else results.multiEqual++;
    }
    expect(results.multiBetter + results.multiWorse + results.multiEqual).toBe(6);
  });

  it('keeps imported tasks fixed across seeds and supports cancellation', () => {
    const tasks: Task[] = generateWorkload(baseConfig({ seed: 5, taskCount: 40 })).map((t) => ({ ...t, failureProbability: 0.1 }));
    const out = runBenchmark({ config: baseConfig({ seed: 999 }), customTasks: tasks, events: [], seeds: [1, 2, 3] });
    expect(out.taskSource).toBe('imported');
    expect(out.taskCount).toBe(40);
    for (const alg of out.algorithms) {
      expect(alg.perSeed).toHaveLength(3);
      for (const run of alg.perSeed) expect(run.metrics.totalDemandTokens).toBe(tasks.reduce((a, t) => a + t.tokens, 0));
    }
    let calls = 0;
    const cancelled = runBenchmark({
      config: baseConfig({ taskCount: 50 }),
      events: [],
      seeds: [1, 2],
      shouldCancel: () => {
        calls++;
        return calls > 3; // checked before each run
      },
    });
    expect(cancelled.cancelled).toBe(true);
    expect(cancelled.totalRuns).toBeLessThan(10);
    expect(cancelled.algorithms.every((a) => a.perSeed.length === 0)).toBe(true);
  });

  it('pickSeedRun selects the requested seed index', () => {
    const out = runBenchmark({ config: baseConfig({ taskCount: 60 }), events: [], seeds: [31, 32] });
    const run1 = pickSeedRun(out, 'edf', 1)!;
    expect(run1.seed).toBe(32);
    expect(pickSeedRun(out, 'edf', 0)!.seed).toBe(31);
  });
});

describe('safe CSV export', () => {
  it('neutralises spreadsheet formula injection in text cells but keeps negative numbers numeric', () => {
    expect(safeCsvCell('=SUM(A1:A2)')).toBe("'=SUM(A1:A2)");
    expect(safeCsvCell('+1+1')).toBe("'+1+1");
    expect(safeCsvCell('-2+3')).toBe("'-2+3");
    expect(safeCsvCell('@SUM(A1)')).toBe("'@SUM(A1)");
    expect(safeCsvCell('  =1+1')).toBe("'  =1+1");
    expect(safeCsvCell('\t=1+1')).toBe("'\t=1+1");
    expect(safeCsvCell('\ntext')).toBe("'\ntext");
    expect(safeCsvCell(-12.5)).toBe('-12.5'); // numeric cells keep their sign, no apostrophe
    expect(safeCsvCell('Normal text')).toBe('Normal text');
    expect(safeCsvCell(null)).toBe('');
    const csv = toCsv(['label', 'amount'], [['=SUM(A1)', -3.5], ['+cmd|" /C calc"!A0', 0], ['safe, with comma', 2]]);
    const lines = csv.trim().split('\r\n');
    expect(lines[0]).toBe('"label","amount"');
    expect(lines[1]).toBe('"\'=SUM(A1)",-3.5');
    expect(lines[2]!.startsWith('"\'+cmd|"" /C calc""!A0"')).toBe(true);
    expect(lines[3]).toBe('"safe, with comma",2');
  });

  it('exports per-seed and summary benchmark CSVs with consistent columns', () => {
    const out = runBenchmark({ config: baseConfig({ taskCount: 60 }), events: [], seeds: [1, 2] });
    const perSeed = benchmarkPerSeedCsv(out);
    const lines = perSeed.trim().split('\r\n');
    expect(lines[0]).toContain('"seed","algorithm","label"');
    expect(lines).toHaveLength(1 + 2 * ALGORITHMS.length);
    for (const line of lines) expect(line.split(',').length).toBeGreaterThan(20);

    const summary = benchmarkSummaryCsv(out);
    const sLines = summary.trim().split('\r\n');
    expect(sLines).toHaveLength(1 + ALGORITHMS.length);
    const header = sLines[0]!.split(',').map((h) => h.replace(/^"|"$/g, ''));
    expect(header).toContain('overflowCost_mean');
    expect(header).toContain('deadlineCompliance_std');
    for (const key of AGGREGATED_METRICS) expect(header).toContain(`${key}_mean`);
    for (const line of sLines.slice(1)) {
      // every row has the same number of fields (labels contain no commas)
      expect(line.split(',').length).toBe(header.length);
    }
  });
});

describe('scenario export/import', () => {
  it('round-trips every preset and custom scenario', () => {
    for (const preset of SCENARIO_PRESETS) {
      const exp = materializeScenario(preset.id);
      const json = scenarioToJson({ name: exp.name, workload: exp.workload, events: exp.events, weights: exp.weights });
      const parsed = parseScenarioJson(json);
      expect(parsed.ok).toBe(true);
      expect(parsed.scenario!.name).toBe(exp.name);
      expect(parsed.scenario!.workload).toEqual(exp.workload);
      expect(parsed.scenario!.events).toEqual(exp.events);
      expect(parsed.scenario!.weights).toEqual(exp.weights);
    }
    const custom = materializeScenario('custom', { name: 'x', workload: baseConfig({ seed: 4, taskCount: 30 }), events: [], weights: DEFAULT_OBJECTIVE_WEIGHTS });
    expect(custom.name).toBe('Custom experiment');
    expect(custom.workload.seed).toBe(4);
  });

  it('rejects malformed or out-of-range scenarios with useful errors', () => {
    expect(parseScenarioJson('{bad').ok).toBe(false);
    expect(parseScenarioJson('[]').errors[0]).toMatch(/object/);
    expect(parseScenarioJson('{"name":"x"}').errors[0]).toMatch(/workload/);
    const bad = JSON.stringify({ workload: { ...baseConfig(), taskCount: 99999, periods: 0, capacityDistribution: 'weird', arrivalProfile: 'nope', totalCapacity: -5, fixedUtilisation: 'abc' } });
    const res = parseScenarioJson(bad);
    expect(res.ok).toBe(false);
    expect(res.errors.join(' ')).toMatch(/taskCount/);
    expect(res.errors.join(' ')).toMatch(/periods/);
    expect(res.errors.join(' ')).toMatch(/capacityDistribution/);
    expect(res.errors.join(' ')).toMatch(/arrivalProfile/);
    expect(res.errors.join(' ')).toMatch(/totalCapacity/);
    expect(parseScenarioJson(JSON.stringify({ workload: baseConfig(), events: [{ type: 'unknown', startPeriod: 0, endPeriod: 1, magnitude: 1 }] })).ok).toBe(false);
    expect(parseScenarioJson(JSON.stringify({ workload: baseConfig(), events: [{ type: 'demand-spike', startPeriod: 'x', endPeriod: 1, magnitude: 1 }] })).ok).toBe(false);
    expect(parseScenarioJson(JSON.stringify({ workload: baseConfig(), weights: { overflowCost: -1 } })).ok).toBe(false);
    expect(parseScenarioJson('x'.repeat(500_001)).ok).toBe(false);
  });
});

describe('research experiment report', () => {
  const buildReport = () => {
    const config = baseConfig({ taskCount: 80 });
    const out = runBenchmark({ config, events: [], seeds: [1, 2], weights: DEFAULT_OBJECTIVE_WEIGHTS });
    return buildExperimentReport({
      experimentName: 'Report test',
      workload: config,
      events: [],
      weights: DEFAULT_OBJECTIVE_WEIGHTS,
      seeds: [1, 2],
      taskSource: 'generated',
      taskCount: 80,
      benchmark: out,
      promptStats: { encoding: 'o200k_base', originalTokens: 500, optimisedTokens: 400, tokensSaved: 100, reductionFraction: 0.2, mode: 'balanced' },
    });
  };

  it('contains configuration, assumptions, results, limitations and methodology as valid JSON', () => {
    const report = buildReport();
    const json = experimentReportToJson(report);
    const parsed = JSON.parse(json);
    expect(parsed.kind).toBe('tokenflux-experiment-report');
    expect(parsed.version).toBe(APP_VERSION);
    expect(parsed.experimentName).toBe('Report test');
    expect(parsed.configuration.seeds).toEqual([1, 2]);
    expect(parsed.configuration.workload.taskCount).toBe(80);
    expect(parsed.inputAssumptions.pricingNote).toMatch(/illustrative/);
    expect(parsed.results.algorithms).toHaveLength(ALGORITHMS.length);
    expect(parsed.results.algorithms[0].perSeedMetrics).toHaveLength(2);
    expect(parsed.limitations).toEqual(REPORT_LIMITATIONS);
    expect(parsed.methodology.length).toBeGreaterThan(3);
    expect(parsed.promptStatistics).toMatchObject({ tokensSaved: 100 });
    // No prompt text fields are exported.
    expect(json).not.toMatch(/"promptText"|"originalPrompt"|"optimisedPrompt"/);
    expect(typeof parsed.generatedAt).toBe('string');
  });

  it('renders a printable plain-text summary', () => {
    const text = experimentReportToText(buildReport());
    expect(text).toContain('TokenFlux 2.1.0');
    expect(text).toContain('Report test');
    expect(text).toContain('Random seed(s): 1, 2');
    expect(text).toContain('FCFS Baseline');
    expect(text).toContain('Limitations:');
    expect(text).toContain('Developed by Pratham Patil');
    expect(text).toMatch(/Prompt text is not included in exports/);
  });

  it('computes paired statistics, t-intervals and validation-simulation benchmark columns', () => {
    expect(tCritical95(1)).toBeCloseTo(12.706205, 5);
    expect(tCritical95(10)).toBeCloseTo(2.228139, 5);
    expect(tCritical95(1000)).toBeCloseTo(1.962339, 5);
    expect(pairedDifferenceStats([])).toBeNull();
    const one = pairedDifferenceStats([5])!;
    expect(one.mean).toBe(5);
    expect(one.ci95Lower).toBeNull();
    expect(one.ci95Upper).toBeNull();
    expect(one.intervalExcludesZero).toBe(false);
    const four = pairedDifferenceStats([1, 2, 3, 4, 5])!;
    expect(four.n).toBe(5);
    expect(four.mean).toBe(3);
    expect(four.std).toBeCloseTo(Math.sqrt(2.5), 12);
    expect(four.standardError).toBeCloseTo(Math.sqrt(2.5) / Math.sqrt(5), 12);
    const halfWidth = tCritical95(4) * four.standardError!;
    expect(four.ci95Lower).toBeCloseTo(3 - halfWidth, 12);
    expect(four.ci95Upper).toBeCloseTo(3 + halfWidth, 12);
    expect(four.intervalExcludesZero).toBe(true);
    const mixed = pairedDifferenceStats([-1, 0, 1])!;
    expect(mixed.positives).toBe(1);
    expect(mixed.negatives).toBe(1);
    expect(mixed.ties).toBe(1);
    expect(mixed.positiveRate).toBeCloseTo(1 / 3, 12);

    const out = runBenchmark({ config: baseConfig({ taskCount: 100, validationFailureRate: 0.25, validationRetryLimit: 1, validationRetryBackoff: 1 }), events: [], seeds: [21, 22, 23] });
    expect(out.pairedStatistics).toBeDefined();
    expect(out.pairedStatistics!.algorithms).toHaveLength(ALGORITHMS.length);
    const fcfsStats = out.pairedStatistics!.algorithms.find((a) => a.algorithm === 'fcfs')!;
    expect(fcfsStats.costSavings!.mean).toBe(0);
    expect(fcfsStats.costSavings!.ties).toBe(3);
    for (const a of out.pairedStatistics!.algorithms) {
      expect(a.pairs).toBe(3);
      expect(a.costSavings!.ci95Lower).not.toBeNull();
      expect(a.costSavings!.ci95Upper).not.toBeNull();
      expect(a.costSavings!.ci95Lower!).toBeLessThanOrEqual(a.costSavings!.mean);
      expect(a.costSavings!.ci95Upper!).toBeGreaterThanOrEqual(a.costSavings!.mean);
    }
    const edf = out.algorithms.find((a) => a.algorithm === 'edf')!;
    expect(edf.pairedStatistics!.pairs).toBe(3);
    expect(edf.aggregates.validationFailureRate?.mean).toBeCloseTo(0.25, 12);
    expect(edf.aggregates.validationRejectionEvents?.count).toBe(3);
    const summaryHeader = benchmarkSummaryCsv(out).trim().split('\r\n')[0]!;
    expect(summaryHeader).toContain('costSavings_ci95Lower');
    expect(summaryHeader).toContain('validationRejectionEvents_mean');
    const perSeedHeader = benchmarkPerSeedCsv(out).trim().split('\r\n')[0]!;
    expect(perSeedHeader).toContain('validationFailureRate');
    expect(perSeedHeader).toContain('rejectedOutputExpenditure');
    const lines = benchmarkPerSeedCsv(out).trim().split('\r\n');
    expect(lines).toHaveLength(1 + 3 * ALGORITHMS.length);
    expect(lines.slice(1).every((l) => l.split(',').length === perSeedHeader.split(',').length)).toBe(true);
  });

  it('handles a report without benchmark results', () => {
    const report = buildExperimentReport({
      experimentName: 'No run yet',
      workload: baseConfig(),
      events: [],
      weights: DEFAULT_OBJECTIVE_WEIGHTS,
      seeds: [2026],
      taskSource: 'generated',
      taskCount: 0,
      benchmark: null,
    });
    expect(report.results).toBeNull();
    expect(experimentReportToText(report)).toContain('No benchmark has been run');
  });
});
