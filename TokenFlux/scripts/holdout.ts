// Reproduce from the Master A engine at 3e8dcff. Refuse to replace the first record.
import { writeFileSync } from 'node:fs';
import { runBenchmark, seedBlock } from '../src/engine/benchmark';
import { materializeScenario } from '../src/engine/scenarios';
import { ENGINE_VERSION } from '../src/engine/version';

if (String(ENGINE_VERSION) !== 'tokenflux-engine-2.1.0-master-a') throw Error('Use the frozen Master A source for replay.');
const preset = 'standard-enterprise';
const { workload: config, events, weights } = materializeScenario(preset);
const seeds = seedBlock(30, true);
const file = 'benchmarks/master-b.json';
writeFileSync(file, JSON.stringify({ status: 'started', seeds }), { flag: 'wx' });
const out = runBenchmark({ config, events, weights, seeds });
if (out.cancelled || out.totalRuns !== 180 || out.algorithms.some(a => a.perSeed.length !== 30)) throw Error('Incomplete holdout');
const algorithms = out.algorithms.map(a => ({
  id: a.algorithm, stats: a.pairedStatistics, relative: a.meanRelativeSavings,
  columns: ['seed','bill','overflow','repeatOverflow','rejectionOverflow','completed','onTime','utilisation','ms','matched'],
  rows: a.perSeed.map(({seed,metrics:m,comparableService}) => [seed,m.totalEstimatedCost,m.overflowCost,
    m.repeatAttemptExpenditure,m.rejectedOutputExpenditure,m.completedTasks,m.onTimeCompleted,
    m.capacityUtilization,m.computeTimeMs,comparableService]),
}));
writeFileSync(file, JSON.stringify({ preset, engine: ENGINE_VERSION, node: process.version, config, events,
  weights, seeds, ms: out.computeTimeMs, algorithms }, null, 2) + '\n');
