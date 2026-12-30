/**
 * Performance / behaviour profiling script (development utility).
 * Run with: npm run bench:profile
 * Produces measured timings for representative task populations and prints
 * algorithm outcomes for every preconfigured scenario.
 */
import { runBenchmark, seedBlock } from '../src/engine/benchmark';
import { runAlgorithm } from '../src/engine/scheduler/algorithms';
import { buildScenario } from '../src/engine/scenarioBuild';
import { buildRecommendation } from '../src/engine/recommendation';

// Fixed development block only. Compare the old dispatch rules under both
// random streams to separate the scheduling effect from the changed draws.
function profileMasterA(): void {
  const { workload: config, weights, events } = materializeScenario('standard-enterprise');
  const seeds = seedBlock(5);
  const run = () => runBenchmark({ config, weights, events, seeds });
  const cold = run();
  const out = run();
  console.log('Five development seeds, cold and warm ms', cold.computeTimeMs, out.computeTimeMs);
  const scenarios = seeds.map(seed => buildScenario({ ...config, seed }, null, events));
  const recommendation = buildRecommendation({ scenario: scenarios[0]!, weights, benchmark: out, objective: 'balanced' });
  console.log('Balanced', recommendation.recommendedAlgorithm, recommendation.isTie);
  for (const a of out.algorithms) {
    const differences = (legacyV2: boolean) => scenarios.map(s => {
      const options = { weights, legacyV2, legacyPolicy: true, includeDetails: false };
      const b = runAlgorithm('fcfs', s, options);
      const c = runAlgorithm(a.algorithm, s, options);
      return b.metrics.totalEstimatedCost - c.metrics.totalEstimatedCost;
    }).reduce((x, y) => x + y, 0) / seeds.length;
    const stats = a.pairedStatistics!;
    const m = a.perSeed[0]!.metrics;
    const old = runAlgorithm(a.algorithm, scenarios[0]!, { weights, legacyV2: true });
    const repeats = old.schedule!.filter(e => e.attempt > 1 && e.overflowTokens > 0);
    console.log(a.algorithm, JSON.stringify({
      old: differences(true), oldRulesNewDraws: differences(false), current: a.meanTotalCostSavings,
      wins: stats.costSavings?.positives, ties: stats.costSavings?.ties,
      ci: [stats.costSavings?.ci95Lower, stats.costSavings?.ci95Upper],
      completed: a.aggregates.completionRate?.mean, onTime: a.aggregates.deadlineCompliance?.mean,
      matched: stats.comparableSavings?.n ?? 0, matchedMean: stats.comparableSavings?.mean,
      first: { oldRepeatOverflow: repeats.map(e => [e.period, e.overflowTokens]),
        oldUnused: old.metrics.unusedPrepaid, unused: m.unusedPrepaid,
        repeat: m.repeatAttemptExpenditure, spend: m.totalEstimatedCost, completed: m.completedTasks },
    }));
  }
}
import { SCENARIO_PRESETS, materializeScenario } from '../src/engine/scenarios';
import { generateWorkload, sanitizeConfig } from '../src/engine/workload';
import { formatPercent, formatTokens } from '../src/engine/finance';

function scenarioSummary(id: string): void {
  const exp = materializeScenario(id);
  const out = runBenchmark({ config: exp.workload, events: exp.events, weights: exp.weights, seeds: [exp.workload.seed] });
  console.log(`\n=== ${exp.name} (tasks=${out.taskCount}, demand=${formatTokens(out.scenarioStats.totalDemandTokens)}, capacity=${formatTokens(out.scenarioStats.totalAvailable)}) ===`);
  for (const a of out.algorithms) {
    const m = a.perSeed[0]!.metrics;
    console.log(
      `${a.label.padEnd(32)} overflow=${formatTokens(m.overflowTokens).padStart(9)} unused=${formatTokens(m.unusedPrepaid).padStart(9)} cost=${m.totalEstimatedCost.toFixed(4).padStart(9)} completion=${formatPercent(m.completionRate).padStart(6)} onTime=${formatPercent(m.deadlineCompliance).padStart(6)} fcfsMinusSpend=${a.meanTotalCostSavings.toFixed(4).padStart(9)} (${a.meanRelativeSavings === null ? 'N/A' : formatPercent(a.meanRelativeSavings)}) time=${m.computeTimeMs.toFixed(1)}ms`,
    );
  }
}

if (process.argv.includes('--master-a')) {
  profileMasterA();
  process.exit(0);
}

console.log('TokenFlux — scenario profiling');
console.log('Signed differences use simulated spend. Check completions and deadlines before comparing service.');
for (const p of SCENARIO_PRESETS) scenarioSummary(p.id);

console.log('\n=== Population scaling (measured wall time for one benchmark seed, 6 algorithms) ===');
for (const taskCount of [100, 500, 1000, 5000, 10000]) {
  const exp = materializeScenario('standard-enterprise');
  const config = sanitizeConfig({ ...exp.workload, taskCount });
  // warm-up (JIT) with a small run
  if (taskCount === 100) {
    const warm = sanitizeConfig({ ...config, taskCount: 50 });
    runBenchmark({ config: warm, events: [], seeds: [config.seed] });
  }
  const t0 = performance.now();
  const out = runBenchmark({ config, events: exp.events, weights: exp.weights, seeds: [config.seed] });
  const elapsed = performance.now() - t0;
  const times = out.algorithms.map((a) => `${a.algorithm}=${a.meanComputeTimeMs.toFixed(1)}ms`).join(' ');
  console.log(`tasks=${String(taskCount).padStart(5)} total=${elapsed.toFixed(0).padStart(6)}ms  ${times}`);
  generateWorkload(config); // keep generator warm for next iteration
}
console.log('\nNote: timings are device/browser dependent; run in the same environment when comparing.');
