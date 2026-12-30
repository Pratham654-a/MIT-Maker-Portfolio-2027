import { useEffect, useMemo, useState } from 'react';
import { Download, FlaskConical, Play, Square, Trash2 } from 'lucide-react';
import { MAX_SEEDS, SEED_COUNTS, seedBlock, AGGREGATED_METRICS, getAlgorithmBenchmark, type MetricKey } from '../engine/benchmark';
import {
  ATOMIC_HEURISTIC_LABELS,
  atomicCost,
  buildAtomicReferenceScenario,
  runAllAtomicHeuristics,
  solveAtomicExact,
  type AtomicHeuristicId,
  type AtomicSolution,
} from '../engine/scheduler/exact';
import { ALGORITHMS, algorithmInfo, type AlgorithmId } from '../engine/scheduler/model';
import { benchmarkPerSeedCsv, benchmarkSummaryCsv } from '../engine/export';
import { formatInt, formatMoney, formatNumber, formatPercent, formatSignedPercent, formatTokens } from '../engine/finance';
import { useExperiment } from '../store/ExperimentContext';
import { downloadTextFile } from '../lib/download';
import { useSimulationWorker } from '../lib/useSimulationWorker';
import { CHART, ChartNote, SeriesChart, SignedBarChart } from '../components/charts';
import {
  Alert,
  Badge,
  Disclosure,
  EmptyState,
  Kpi,
  NumberInput,
  PageHeader,
  Panel,
  ProgressBar,
  StatRow,
  TableWrap,
} from '../components/ui';

const METRIC_META: Record<MetricKey, { label: string; digits: number; kind: 'tokens' | 'money' | 'fraction' | 'number' | 'ms' }> = {
  totalDemandTokens: { label: 'Total demand tokens', digits: 0, kind: 'tokens' },
  consumedTokens: { label: 'Consumed tokens (incl. retries)', digits: 0, kind: 'tokens' },
  prepaidUsed: { label: 'Prepaid tokens used', digits: 0, kind: 'tokens' },
  overflowTokens: { label: 'Overflow tokens', digits: 0, kind: 'tokens' },
  unusedPrepaid: { label: 'Unused prepaid tokens', digits: 0, kind: 'tokens' },
  overflowCost: { label: 'Overflow cost', digits: 4, kind: 'money' },
  totalEstimatedCost: { label: 'Total estimated cost', digits: 4, kind: 'money' },
  capacityUtilization: { label: 'Capacity utilisation', digits: 4, kind: 'fraction' },
  completionRate: { label: 'Completion rate', digits: 4, kind: 'fraction' },
  deadlineCompliance: { label: 'On-time compliance', digits: 4, kind: 'fraction' },
  deadlineViolations: { label: 'Deadline violations', digits: 0, kind: 'number' },
  meanWaitingBuckets: { label: 'Mean waiting (buckets)', digits: 2, kind: 'number' },
  meanWaitingHours: { label: 'Mean waiting (hours)', digits: 2, kind: 'number' },
  meanPriorityWeightedDelay: { label: 'Priority-weighted delay', digits: 3, kind: 'number' },
  retryTokens: { label: 'Failed and rejected attempt tokens', digits: 2, kind: 'tokens' },
  retryOverheadRatio: { label: 'Retry overhead ratio', digits: 4, kind: 'fraction' },
  totalFailures: { label: 'Total failed attempts', digits: 0, kind: 'number' },
  permanentlyFailedTasks: { label: 'Permanently failed tasks', digits: 2, kind: 'number' },
  deferredTasks: { label: 'Deferred tasks', digits: 2, kind: 'number' },
  failureRecoveryRate: { label: 'Failure recovery rate', digits: 4, kind: 'fraction' },
  failureAdditionalOverflowCost: { label: 'Extra overflow cost from failures', digits: 4, kind: 'money' },
  computeTimeMs: { label: 'Compute time (measured)', digits: 2, kind: 'ms' },
  validationFailureRate: { label: 'Simulated validation rejection rate', digits: 4, kind: 'fraction' },
  validationRejectionEvents: { label: 'Validation rejection events', digits: 2, kind: 'number' },
  executionCompletedTasks: { label: 'Execution-completed tasks', digits: 2, kind: 'number' },
  validatedOutputs: { label: 'Validated outputs', digits: 2, kind: 'number' },
  rejectedOutputs: { label: 'Rejected outputs', digits: 2, kind: 'number' },
  firstAttemptAccepted: { label: 'First-attempt accepted', digits: 2, kind: 'number' },
  firstAttemptAcceptanceRate: { label: 'First-attempt acceptance rate', digits: 4, kind: 'fraction' },
  finalAcceptanceRate: { label: 'Final acceptance rate', digits: 4, kind: 'fraction' },
  deadlineAdjustedAcceptedRate: { label: 'On-time accepted rate', digits: 4, kind: 'fraction' },
  retryExpenditure: { label: 'Failed and rejected attempt overflow', digits: 4, kind: 'money' },
  repeatAttemptExpenditure: { label: 'Repeat attempt overflow', digits: 4, kind: 'money' },
  rejectedOutputExpenditure: { label: 'Rejected-output expenditure', digits: 4, kind: 'money' },
  usefulValidatedTokens: { label: 'Tokens in validated outputs', digits: 0, kind: 'tokens' },
  costPerCompletedTask: { label: 'Cost per completed task', digits: 4, kind: 'money' },
  costPerValidatedOutput: { label: 'Cost per validated output', digits: 4, kind: 'money' },
};

function formatMetric(key: MetricKey, value: number | null | undefined, currency: string): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  const meta = METRIC_META[key];
  switch (meta.kind) {
    case 'tokens':
      return formatInt(value);
    case 'money':
      return formatMoney(value, currency, meta.digits);
    case 'fraction':
      return formatPercent(value);
    case 'ms':
      return `${formatNumber(value, 2)} ms`;
    default:
      return formatNumber(value, meta.digits);
  }
}

function exactGapPct(cost: number, exact: number): string {
  if (!Number.isFinite(cost) || !Number.isFinite(exact)) return 'N/A';
  if (exact === 0) return cost === 0 ? '0.0%' : 'N/A';
  return `${(((cost - exact) / exact) * 100).toFixed(1)}%`;
}

export default function AlgorithmBenchmarks() {
  const { config, seeds, customTasks, benchmark, setBenchmark, setSeeds, toast } = useExperiment();
  const worker = useSimulationWorker();
  const [metric, setMetric] = useState<MetricKey>('totalEstimatedCost');
  const [seedInput, setSeedInput] = useState('');
  const [exactSeed, setExactSeed] = useState(7);
  const [bestAlg, setBestAlg] = useState<AlgorithmId>('multi-objective');
  const currency = config.workload.currency;
  const running = worker.progress.running;

  useEffect(() => {
    setBestAlg('multi-objective');
  }, [benchmark]);

  const runBenchmark = async () => {
    try {
      const out = await worker.runBenchmarkJob({
        config: config.workload,
        customTasks,
        events: config.events,
        weights: config.weights,
        seeds,
      });
      if (!out.algorithms[0]?.perSeed.length) {
        toast('Cancelled before a complete seed. No new comparison is available.', 'warn');
        return;
      }
      setBenchmark(out);
      if (out.cancelled) toast(`Benchmark cancelled after ${out.totalRuns} run(s). Partial results are marked.`, 'warn');
      else toast(`Completed ${out.totalRuns} runs (${seeds.length} seed(s) × ${ALGORITHMS.length} algorithms) in ${formatNumber(out.computeTimeMs, 0)} ms.`, 'success');
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      if (message !== 'Worker terminated.') toast(`Benchmark failed: ${message}`, 'error');
    }
  };

  const addSeed = () => {
    const n = Number(seedInput);
    if (!Number.isFinite(n) || n <= 0 || !Number.isInteger(n)) {
      toast('Enter a positive whole number as a seed.', 'warn');
      return;
    }
    if (seeds.includes(n)) {
      toast(`Seed ${n} is already in the list.`, 'info');
      return;
    }
    if (seeds.length >= MAX_SEEDS) {
      toast(`At most ${MAX_SEEDS} seeds are supported per benchmark.`, 'warn');
      return;
    }
    setSeeds([...seeds, n]);
    setSeedInput('');
  };

  const removeSeed = (s: number) => {
    if (seeds.length <= 1) {
      toast('Keep at least one seed.', 'warn');
      return;
    }
    setSeeds(seeds.filter((x) => x !== s));
  };

  const bestBySaving = useMemo(() => {
    if (!benchmark) return null;
    const candidates = benchmark.algorithms.filter((a) => a.algorithm !== 'fcfs');
    return candidates.reduce((a, b) => (b.meanTotalCostSavings > a.meanTotalCostSavings ? b : a), candidates[0] ?? benchmark.algorithms[0]!);
  }, [benchmark]);

  const sortedAlgorithms = useMemo(() => {
    if (!benchmark) return [];
    return [...benchmark.algorithms].sort((a, b) => {
      if (a.algorithm === 'fcfs') return 1;
      if (b.algorithm === 'fcfs') return -1;
      return b.meanTotalCostSavings - a.meanTotalCostSavings;
    });
  }, [benchmark]);

  const savingsData = useMemo(
    () =>
      benchmark
        ? benchmark.algorithms.map((a) => ({
            name: algorithmInfo(a.algorithm).short,
            savings: a.meanTotalCostSavings,
          }))
        : [],
    [benchmark],
  );

  const metricBarData = useMemo(() => {
    if (!benchmark) return [];
    return benchmark.algorithms.map((a) => ({
      name: algorithmInfo(a.algorithm).short,
      value: a.aggregates[metric]?.mean ?? 0,
    }));
  }, [benchmark, metric]);

  const exactScenario = useMemo(() => buildAtomicReferenceScenario(exactSeed, config.weights), [exactSeed, config.weights]);
  const exactSolution = useMemo(() => solveAtomicExact(exactScenario), [exactScenario]);
  const atomicHeuristics = useMemo(() => runAllAtomicHeuristics(exactScenario), [exactScenario]);
  const atomicRows: { id: string; label: string; solution: AtomicSolution; optimal: boolean }[] = useMemo(
    () => [
      { id: 'exact', label: 'Exact reference (enumeration + branch-and-bound)', solution: exactSolution, optimal: true },
      ...atomicHeuristics.map((s) => ({ id: s.label, label: ATOMIC_HEURISTIC_LABELS[s.label as AtomicHeuristicId] ?? s.label, solution: s, optimal: false })),
    ],
    [exactSolution, atomicHeuristics],
  );
  const atomicPrice = exactScenario.overflowPricePerMillion;
  const atomicFixed = atomicCost(exactScenario, exactSolution.assignment);

  const selectedAlgBenchmark = benchmark ? getAlgorithmBenchmark(benchmark, bestAlg) : undefined;

  return (
    <div className="fade-in">
      <PageHeader
        title="Algorithm Benchmarks"
        description="Controlled comparison across seeds: every algorithm sees the identical task list, bucket capacity, failure events and objective weights within each seed. Aggregates report mean, median, sample standard deviation, minimum and maximum. Negative savings are shown, never hidden."
        badge={<Badge tone="cyan">Controlled comparison</Badge>}
        actions={
          <>
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={() => {
                setBenchmark(null);
                toast('Cleared benchmark results from memory.', 'info');
              }}
              disabled={!benchmark || running}
            >
              <Trash2 size={13} /> Clear results
            </button>
            <button type="button" className="btn btn-primary btn-sm" onClick={runBenchmark} disabled={running}>
              <Play size={13} /> {running ? 'Running…' : benchmark ? 'Re-run benchmark' : 'Run benchmark'}
            </button>
          </>
        }
      />

      <div className="grid gap-4 xl:grid-cols-[400px_1fr]">
        <Panel title="Benchmark design" subtitle="Seeds, workload source and worker execution. Each seed regenerates the synthetic workload and failure rolls; all six algorithms share them within that seed.">
          <div className="rounded-lg border border-border bg-panel2 px-3 py-2.5">
            <StatRow label="Task source" value={customTasks ? `Imported list (${customTasks.length.toLocaleString('en-US')} tasks, fixed across seeds)` : `Generated deterministically (seed-dependent)`} />
            <StatRow label="Failure events" value={config.events.length === 0 ? 'None' : `${config.events.length} applied identically to every run`} />
            <StatRow label="Baseline" value="FCFS Baseline" />
            <StatRow label="Planned runs" value={`${seeds.length} seed${seeds.length === 1 ? '' : 's'} × ${ALGORITHMS.length} algorithms = ${seeds.length * ALGORITHMS.length}`} />
          </div>

          <div className="mt-3">
            <div className="field-label">Seeds ({seeds.length} of {MAX_SEEDS})</div>
            <div className="mb-2 flex flex-wrap items-center gap-2">
              <span className="text-[12px] text-muted">Replace with development seeds</span>
              {SEED_COUNTS.map(n => (
                <button key={n} type="button" className="btn btn-secondary btn-sm" disabled={running}
                  onClick={() => setSeeds(seedBlock(n))}>{n}</button>
              ))}
              <button type="button" className="btn btn-secondary btn-sm" disabled={running}
                onClick={() => setSeeds(seedBlock(30, true))}>Replay 30 evaluated seeds</button>
            </div>
            <p className="field-hint">The reserved block was evaluated in Master B. Loading these IDs replaces the seed list only. A replay uses your current settings.</p>
            <div className="flex flex-wrap gap-1.5">
              {seeds.map((s) => (
                <span key={s} className="inline-flex items-center gap-1 rounded-md border border-borderstrong bg-panel2 py-1 pr-1 pl-2 text-[11.5px] text-text">
                  <span className="mono">{s}</span>
                  <button
                    type="button"
                    className="cursor-pointer rounded p-0.5 text-faint hover:bg-panel3 hover:text-bad disabled:cursor-not-allowed disabled:opacity-35"
                    onClick={() => removeSeed(s)}
                    disabled={seeds.length <= 1}
                    aria-label={`Remove seed ${s}`}
                  >
                    ×
                  </button>
                </span>
              ))}
            </div>
            <div className="mt-2 flex gap-2">
              <input
                type="number"
                className="input tabular"
                placeholder="Add another seed…"
                aria-label="New seed"
                value={seedInput}
                min={1}
                step={1}
                onChange={(e) => setSeedInput(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') addSeed();
                }}
              />
              <button type="button" className="btn btn-secondary" onClick={addSeed} disabled={seeds.length >= MAX_SEEDS}>
                Add seed
              </button>
            </div>
            <p className="field-hint">
              Changing seeds or configuration clears benchmark results so stale comparisons are never shown. With imported tasks, every seed uses the identical task list and only failure rolls change.
            </p>
          </div>

          {running ? (
            <div className="mt-3 flex flex-col gap-2" role="status" aria-live="polite">
              <ProgressBar value={worker.progress.completed} max={Math.max(1, worker.progress.total)} label={worker.progress.message || 'Running benchmark…'} />
              <div className="flex items-center justify-between gap-2">
                <span className="tabular text-[11.5px] text-muted">
                  {worker.progress.completed} / {worker.progress.total} runs complete
                </span>
                <button type="button" className="btn btn-danger btn-sm" onClick={worker.cancel}>
                  <Square size={12} /> Cancel
                </button>
              </div>
            </div>
          ) : null}
          {worker.error ? (
            <div className="mt-3">
              <Alert tone="error" title="Worker error">{worker.error}</Alert>
            </div>
          ) : null}

          <div className="mt-3 flex flex-wrap gap-2">
            <button type="button" className="btn btn-primary" onClick={runBenchmark} disabled={running}>
              <FlaskConical size={14} /> {running ? 'Benchmark running…' : 'Run multi-seed benchmark'}
            </button>
          </div>
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            Runs execute sequentially inside a Web Worker; the interface stays responsive and cancellation stops after the current algorithm run. Aggregates only include seeds whose six runs completed.
          </p>
        </Panel>

        <div className="flex min-w-0 flex-col gap-4">
          {!benchmark ? (
            <Panel title="Results" subtitle="No benchmark results in memory.">
              <EmptyState
                icon={<FlaskConical size={26} />}
                title="Run a benchmark to compare algorithms"
                description={`You will get aggregated mean / median / std / min / max for ${AGGREGATED_METRICS.length} metrics per algorithm, paired 95% t-intervals versus FCFS, signed savings, per-seed CSV export, a summary CSV and an exact-reference check for a small atomic scheduling model.`}
                action={
                  <button type="button" className="btn btn-primary" onClick={runBenchmark} disabled={running}>
                    <Play size={14} /> Run benchmark now
                  </button>
                }
              />
            </Panel>
          ) : (
            <>
              {benchmark.cancelled ? (
                <Alert tone="warn" title="Partial benchmark — cancelled">
                  Completed {benchmark.totalRuns} of {benchmark.plannedRuns ?? benchmark.seeds.length * ALGORITHMS.length} planned runs. Only complete seeds (all six algorithms) are included in aggregates. Treat all comparisons as incomplete.
                </Alert>
              ) : null}

              <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
                <Kpi
                  label="FCFS minus lowest-spend alternative"
                  value={`${(bestBySaving?.meanTotalCostSavings ?? 0) > 0 ? '+' : ''}${formatMoney(bestBySaving?.meanTotalCostSavings ?? null, currency)}`}
                  sub={`${bestBySaving?.label ?? '—'} · ${formatSignedPercent(bestBySaving?.meanRelativeSavings ?? null)} relative · may reflect fewer completions`}
                  provenance="simulated"
                  tone={(bestBySaving?.meanTotalCostSavings ?? 0) > 1e-9 ? 'good' : (bestBySaving?.meanTotalCostSavings ?? 0) < -1e-9 ? 'bad' : 'default'}
                />
                <Kpi
                  label="Runs included"
                  value={`${(benchmark.algorithms[0]?.perSeed.length ?? 0) * ALGORITHMS.length} / ${benchmark.seeds.length * ALGORITHMS.length}`}
                  sub={`${benchmark.seeds.length} seed${benchmark.seeds.length === 1 ? '' : 's'} · seeds ${benchmark.seeds.join(', ')}`}
                  provenance="simulated"
                />
                <Kpi
                  label="Mean compute per algorithm run"
                  value={`${formatNumber(
                    benchmark.algorithms.reduce((a, x) => a + x.meanComputeTimeMs, 0) / Math.max(1, benchmark.algorithms.length),
                    2,
                  )} ms`}
                  sub="Measured inside the worker on this device; varies with hardware, task count and load."
                  provenance="measured"
                />
                <Kpi
                  label="Benchmark wall time"
                  value={`${formatNumber(benchmark.computeTimeMs, 0)} ms`}
                  sub={`${benchmark.taskSource} workload · ${benchmark.taskCount.toLocaleString('en-US')} tasks · ${benchmark.config.periods} buckets`}
                  provenance="measured"
                />
              </div>

              <Panel
                title="Paired differences vs FCFS (95% t-intervals)"
                subtitle="Raw spend differences use FCFS minus candidate. Task counts use candidate minus FCFS. Matched spend uses only seeds with identical service outcomes."
                actions={<Badge tone="neutral">Exploratory statistics</Badge>}
              >
                {benchmark.pairedStatistics ? (
                  <>
                    <TableWrap maxHeight={360}>
                      <table className="w-full min-w-[920px] border-collapse text-left">
                        <thead className="sticky top-0 z-10 bg-panel2">
                          <tr>
                            <th className="th">Algorithm</th>
                            <th className="th text-right">Pairs</th>
                            <th className="th text-right">Mean raw difference</th>
                            <th className="th text-right">Median</th>
                            <th className="th text-right">SD</th>
                            <th className="th text-right">Min / max</th>
                            <th className="th text-right">Mean Δ completed / on time</th>
                            <th className="th text-right">Matched mean (pairs)</th>
                            <th className="th text-right">95% CI (cost saving)</th>
                            <th className="th text-right">Win / tie / loss</th>
                            <th className="th text-right">Overflow tokens saved (mean)</th>
                            <th className="th text-right">95% CI (overflow tokens)</th>
                          </tr>
                        </thead>
                        <tbody>
                          {benchmark.pairedStatistics.algorithms.map((a) => {
                            const cost = a.costSavings;
                            const ov = a.overflowTokensSaved;
                            const sign = cost && cost.mean > 0 ? '+' : '';
                            return (
                              <tr key={a.algorithm}>
                                <td className="td font-medium">{a.label}</td>
                                <td className="td tabular text-right">{a.pairs}</td>
                                <td className="td tabular text-right">
                                  {cost ? `${sign}${formatMoney(cost.mean, currency, 4)}` : 'N/A'}
                                </td>
                                <td className="td tabular text-right">
                                  {formatMoney(cost?.median, currency, 4)}
                                </td>
                                <td className="td tabular text-right">{formatMoney(cost?.std, currency, 4)}</td>
                                <td className="td tabular text-right">{formatMoney(cost?.min, currency, 4)} / {formatMoney(cost?.max, currency, 4)}</td>
                                <td className="td tabular text-right">{formatNumber(a.completedDelta?.mean, 2)} / {formatNumber(a.onTimeDelta?.mean, 2)}</td>
                                <td className="td tabular text-right">{formatMoney(a.comparableSavings?.mean, currency, 4)} ({a.comparableSavings?.n ?? 0})</td>
                                <td className="td tabular text-right">
                                  {cost?.std === 0 ? 'Constant sample' : cost && cost.ci95Lower !== null && cost.ci95Upper !== null
                                    ? `[${formatMoney(cost.ci95Lower, currency, 4)}, ${formatMoney(cost.ci95Upper, currency, 4)}]${cost.intervalExcludesZero ? ' excludes 0' : ' includes 0'}`
                                    : 'N/A (n < 2)'}
                                </td>
                                <td className="td tabular text-right">
                                  {cost ? `${cost.positives} / ${cost.ties} / ${cost.negatives}` : 'N/A'}
                                </td>
                                <td className="td tabular text-right">{ov ? formatTokens(ov.mean) : 'N/A'}</td>
                                <td className="td tabular text-right">
                                  {ov?.std === 0 ? 'Constant sample' : ov && ov.ci95Lower !== null && ov.ci95Upper !== null
                                    ? `[${formatTokens(ov.ci95Lower)}, ${formatTokens(ov.ci95Upper)}]`
                                    : 'N/A (n < 2)'}
                                </td>
                              </tr>
                            );
                          })}
                        </tbody>
                      </table>
                    </TableWrap>
                    <p className="mt-2 text-[11.5px] leading-relaxed text-muted">{benchmark.pairedStatistics.note}</p>
                    {benchmark.pairedStatistics.seedCount < 2 ? (
                      <p className="mt-1 text-[11.5px] leading-relaxed text-warn">
                        Only one seed is selected, so no confidence interval or sample spread can be estimated. Add seeds for paired variability.
                      </p>
                    ) : (
                      <p className="mt-1 text-[11.5px] leading-relaxed text-faint">
                        Intervals describe variation across the selected deterministic seeds only. They are not a random sample of real traffic and do not establish statistical significance for production decisions.
                      </p>
                    )}
                  </>
                ) : (
                  <p className="text-[12.5px] text-muted">This saved snapshot predates paired statistics. Re-run the benchmark to compute paired 95% intervals.</p>
                )}
              </Panel>

              <div className="grid gap-4 xl:grid-cols-2">
                <Panel title="Mean cost difference vs FCFS" subtitle="FCFS spend minus candidate spend. Positive differences can reflect fewer completions. Check service by seed before drawing conclusions.">
                  <SignedBarChart
                    data={savingsData}
                    xKey="name"
                    valueKey="savings"
                    name="Mean saving vs FCFS"
                    height={260}
                    valueFormatter={(v) => formatMoney(v, currency)}
                  />
                  <ChartNote>
                    Relative savings are N/A when the FCFS baseline cost is zero. Fixed prepaid cost is identical across algorithms, so differences come entirely from overflow expenditure.
                  </ChartNote>
                </Panel>
                <Panel
                  title="Metric by algorithm"
                  subtitle="Mean across seeds for the selected metric. Failed or undefined per-seed values are excluded, and a metric with no valid values is reported as N/A."
                  actions={
                    <select
                      aria-label="Metric"
                      className="input w-auto max-w-[250px] cursor-pointer py-1 text-[12px]"
                      value={metric}
                      onChange={(e) => setMetric(e.target.value as MetricKey)}
                    >
                      {AGGREGATED_METRICS.map((k) => (
                        <option key={k} value={k}>
                          {METRIC_META[k].label}
                        </option>
                      ))}
                    </select>
                  }
                >
                  <SeriesChart
                    data={metricBarData}
                    xKey="name"
                    height={260}
                    legend={false}
                    valueFormatter={(v) => formatMetric(metric, v, currency)}
                    yFormatter={(v) =>
                      METRIC_META[metric].kind === 'money'
                        ? `${currency} ${Math.abs(v) >= 100 ? v.toFixed(0) : v.toFixed(Math.abs(v) < 1 ? 3 : 2)}`
                        : METRIC_META[metric].kind === 'fraction'
                          ? `${(v * 100).toFixed(1)}%`
                          : String(Number(v.toFixed(2)))
                    }
                    series={[{ key: 'value', label: METRIC_META[metric].label, color: metric === 'computeTimeMs' ? CHART.cyan : CHART.accent, kind: 'bar' }]}
                  />
                  <ChartNote>
                    This chart shows the raw mean. Hovering or exporting the table reveals spread (std, min, max). One observation cannot estimate variability.
                  </ChartNote>
                </Panel>
              </div>

              <Panel
                title="Mean / median / std / min / max by algorithm"
                subtitle={`${benchmark.algorithms[0]?.perSeed.length ?? 0} complete seeds · sample std (n−1) · sort order: best mean saving first (FCFS last) · baseline FCFS`}
                actions={
                  <>
                    <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadTextFile('tokenflux-benchmark-summary.csv', benchmarkSummaryCsv(benchmark), 'text/csv;charset=utf-8')}>
                      <Download size={13} /> Summary CSV (all aggregates)
                    </button>
                    <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadTextFile('tokenflux-benchmark-per-seed.csv', benchmarkPerSeedCsv(benchmark), 'text/csv;charset=utf-8')}>
                      <Download size={13} /> Per-seed CSV
                    </button>
                  </>
                }
              >
                <TableWrap maxHeight={420}>
                  <table className="w-full min-w-[1080px] border-collapse text-left">
                    <thead className="sticky top-0 z-10 bg-panel2">
                      <tr>
                        <th className="th">Algorithm</th>
                        <th className="th text-right">Seeds</th>
                        <th className="th text-right">Mean cost</th>
                        <th className="th text-right">Mean saving vs FCFS</th>
                        <th className="th text-right">Relative</th>
                        <th className="th text-right">Overflow tokens (mean ± std)</th>
                        <th className="th text-right">Unused prepaid (mean)</th>
                        <th className="th text-right">Completion (mean)</th>
                        <th className="th text-right">On-time (mean)</th>
                        <th className="th text-right">Objective (mean)</th>
                        <th className="th text-right">Compute ms (mean ± std)</th>
                      </tr>
                    </thead>
                    <tbody>
                      {sortedAlgorithms.map((a) => {
                        const base = a.algorithm === 'fcfs';
                        const lowest = !base && bestBySaving && Math.abs(a.meanTotalCostSavings - bestBySaving.meanTotalCostSavings) <= 1e-12;
                        const ov = a.aggregates.overflowTokens;
                        const ct = a.aggregates.computeTimeMs;
                        return (
                          <tr key={a.algorithm} className={lowest ? 'bg-accentsoft/40' : undefined}>
                            <td className="td">
                              <div className="flex flex-wrap items-center gap-1.5">
                                <span className="font-medium">{a.label}</span>
                                {base ? <Badge>Baseline</Badge> : null}
                                {lowest ? <Badge>Lowest candidate spend</Badge> : null}
                                {!base && a.perSeed.some((run, i) => {
                                  const ref = benchmark.algorithms.find((b) => b.algorithm === 'fcfs')?.perSeed[i]?.metrics;
                                  return run.comparableService === false || run.metrics.completedTasks !== ref?.completedTasks || run.metrics.onTimeCompleted !== ref?.onTimeCompleted;
                                }) ? <Badge tone="warn">Service differs</Badge> : null}
                                {a.perSeed.some((r) => r.negativeSavings) && !base ? <Badge tone="bad" title="At least one seed produced negative savings for this algorithm.">Negative seed</Badge> : null}
                              </div>
                              <div className="mono mt-0.5 text-[10.5px] text-faint">{a.algorithm}</div>
                            </td>
                            <td className="td tabular text-right">{a.perSeed.length}</td>
                            <td className="td tabular text-right">{formatMoney(a.aggregates.totalEstimatedCost?.mean, currency)}</td>
                            <td className={`td tabular text-right ${a.meanTotalCostSavings < -1e-12 ? 'text-bad' : a.meanTotalCostSavings > 1e-12 ? 'text-good' : ''}`}>
                              {base ? '—' : `${a.meanTotalCostSavings > 0 ? '+' : ''}${formatMoney(a.meanTotalCostSavings, currency)}`}
                            </td>
                            <td className="td tabular text-right">{base ? '—' : formatSignedPercent(a.meanRelativeSavings)}</td>
                            <td className="td tabular text-right">
                              {ov ? `${formatTokens(ov.mean)} ± ${formatTokens(ov.std)}` : 'N/A'}
                            </td>
                            <td className="td tabular text-right">{formatTokens(a.aggregates.unusedPrepaid?.mean)}</td>
                            <td className="td tabular text-right">{formatPercent(a.aggregates.completionRate?.mean)}</td>
                            <td className="td tabular text-right">{formatPercent(a.aggregates.deadlineCompliance?.mean)}</td>
                            <td className="td tabular text-right">{formatNumber(a.meanObjectiveTotal, 4)}</td>
                            <td className="td tabular text-right">{ct ? `${formatNumber(ct.mean, 2)} ± ${formatNumber(ct.std, 2)}` : 'N/A'}</td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </TableWrap>
                <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
                  Seed count per algorithm equals the number of seeds whose complete six-algorithm block finished. CSV cells that begin with spreadsheet formula characters are prefixed with an apostrophe; numbers keep their sign.
                </p>
              </Panel>

              <Panel
                title="Full aggregate table (mean · median · std · min · max)"
                subtitle="Every aggregated metric for every algorithm. Values are simulated except computeTimeMs, which is measured. N/A means no finite per-seed value existed."
              >
                <div className="mb-3 flex flex-wrap items-center gap-2">
                  <span className="section-label">Highlight algorithm</span>
                  <select aria-label="Algorithm" className="input w-auto cursor-pointer py-1 text-[12px]" value={bestAlg} onChange={(e) => setBestAlg(e.target.value as AlgorithmId)}>
                    {ALGORITHMS.map((a) => (
                      <option key={a.id} value={a.id}>
                        {a.label}
                      </option>
                    ))}
                  </select>
                  {selectedAlgBenchmark ? (
                    <span className="text-[11.5px] text-faint">
                      {selectedAlgBenchmark.perSeed.length} seed run{selectedAlgBenchmark.perSeed.length === 1 ? '' : 's'} · savings {formatMoney(selectedAlgBenchmark.meanTotalCostSavings, currency)} ({formatSignedPercent(selectedAlgBenchmark.meanRelativeSavings)})
                    </span>
                  ) : null}
                </div>
                <TableWrap maxHeight={520}>
                  <table className="w-full min-w-[860px] border-collapse text-left">
                    <thead className="sticky top-0 z-10 bg-panel2">
                      <tr>
                        <th className="th">Metric</th>
                        <th className="th text-right">Mean</th>
                        <th className="th text-right">Median</th>
                        <th className="th text-right">Std (n−1)</th>
                        <th className="th text-right">Min</th>
                        <th className="th text-right">Max</th>
                        <th className="th text-right">Count</th>
                      </tr>
                    </thead>
                    <tbody>
                      {selectedAlgBenchmark ? (
                        AGGREGATED_METRICS.map((key) => {
                          const agg = selectedAlgBenchmark.aggregates[key];
                          return (
                            <tr key={key}>
                              <td className="td">
                                {METRIC_META[key].label}
                                {key === 'computeTimeMs' ? <Badge tone="cyan" title="Measured wall-clock time">Measured</Badge> : null}
                              </td>
                              <td className="td tabular text-right">{agg ? formatMetric(key, agg.mean, currency) : 'N/A'}</td>
                              <td className="td tabular text-right">{agg ? formatMetric(key, agg.median, currency) : 'N/A'}</td>
                              <td className="td tabular text-right">{agg && agg.std !== null ? formatMetric(key, agg.std, currency) : 'N/A'}</td>
                              <td className="td tabular text-right">{agg ? formatMetric(key, agg.min, currency) : 'N/A'}</td>
                              <td className="td tabular text-right">{agg ? formatMetric(key, agg.max, currency) : 'N/A'}</td>
                              <td className="td tabular text-right">{agg?.count ?? 'N/A'}</td>
                            </tr>
                          );
                        })
                      ) : (
                        <tr>
                          <td className="td text-muted" colSpan={7}>No benchmark data for this algorithm.</td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </TableWrap>
                <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
                  Std uses the sample formula with n−1; one observation gives N/A. “Count” is the number of finite per-seed values included in the aggregate.
                </p>
              </Panel>

              <div className="grid gap-4 xl:grid-cols-[1fr_1fr]">
                <Disclosure summary="Per-seed results (exact values, including negative savings)" defaultOpen={false}>
                  <TableWrap maxHeight={360}>
                    <table className="w-full min-w-[900px] border-collapse text-left">
                      <thead className="sticky top-0 bg-panel2">
                        <tr>
                          <th className="th">Seed</th>
                          <th className="th">Algorithm</th>
                          <th className="th text-right">Cost</th>
                          <th className="th text-right">Saving vs FCFS</th>
                          <th className="th text-right">Relative</th>
                          <th className="th text-right">Overflow tokens</th>
                          <th className="th text-right">Unused prepaid</th>
                          <th className="th text-right">On-time</th>
                          <th className="th text-right">Compute ms</th>
                        </tr>
                      </thead>
                      <tbody>
                        {benchmark.algorithms.flatMap((a) =>
                          a.perSeed.map((r) => (
                            <tr key={`${a.algorithm}-${r.seed}`}>
                              <td className="td tabular">{r.seed}</td>
                              <td className="td">{a.label}</td>
                              <td className="td tabular text-right">{formatMoney(r.metrics.totalEstimatedCost, currency)}</td>
                              <td className={`td tabular text-right ${r.totalCostSavings < -1e-12 ? 'text-bad' : r.totalCostSavings > 1e-12 ? 'text-good' : ''}`}>
                                {a.algorithm === 'fcfs' ? '—' : `${r.totalCostSavings > 0 ? '+' : ''}${formatMoney(r.totalCostSavings, currency)}`}
                              </td>
                              <td className="td tabular text-right">{a.algorithm === 'fcfs' ? '—' : formatSignedPercent(r.relativeSavings)}</td>
                              <td className="td tabular text-right">{formatInt(r.metrics.overflowTokens)}</td>
                              <td className="td tabular text-right">{formatInt(r.metrics.unusedPrepaid)}</td>
                              <td className="td tabular text-right">{formatPercent(r.metrics.deadlineCompliance)}</td>
                              <td className="td tabular text-right">{formatNumber(r.metrics.computeTimeMs, 2)}</td>
                            </tr>
                          )),
                        )}
                      </tbody>
                    </table>
                  </TableWrap>
                </Disclosure>

                <Disclosure summary="Compare benchmark result for one algorithm (non-optimality caveat)" defaultOpen={false}>
                  <p>
                    {selectedAlgBenchmark ? selectedAlgBenchmark.label : '—'} is a deterministic heuristic. It is not guaranteed to minimise the objective or cost, and a better solution may exist for any scenario. The exact solver below applies only to a separate, small, non-preemptive atomic model and is not a proof of optimality for the main preemptive simulator.
                  </p>
                  <div className="mt-2 grid gap-1">
                    <StatRow label="Mean avoided overflow expenditure" value={formatMoney(selectedAlgBenchmark?.meanAvoidedOverflow ?? null, currency)} />
                    <StatRow label="Mean total cost saving vs FCFS" value={formatMoney(selectedAlgBenchmark?.meanTotalCostSavings ?? null, currency)} />
                    <StatRow label="Mean relative saving" value={formatSignedPercent(selectedAlgBenchmark?.meanRelativeSavings ?? null)} />
                    <StatRow label="Mean utilisation improvement" value={selectedAlgBenchmark ? `${selectedAlgBenchmark.meanUtilizationImprovementPp.toFixed(2)} pp` : 'N/A'} />
                    <StatRow label="Mean objective total (lower is better)" value={formatNumber(selectedAlgBenchmark?.meanObjectiveTotal ?? null, 4)} />
                  </div>
                </Disclosure>
              </div>
            </>
          )}
        </div>
      </div>

      <Panel
        className="mt-4"
        title="Exact reference vs heuristic on a small atomic model"
        subtitle="A separate didactic model proves the optimal solution by exhaustive enumeration with branch-and-bound. Each task is assigned whole to one bucket between its arrival and deadline, or left unassigned with a violation penalty. Tokens beyond a bucket's capacity are overflow. This is NOT the preemptive simulator: results are not a certificate for the main benchmark."
        actions={<Badge tone="cyan">Exact optimum</Badge>}
      >
        <Alert tone="info" title="Model differences you should keep in mind">
          The main simulator allows preemptive token-by-token allocation, retries, failure events and per-attempt failure rolls. The exact reference is non-preemptive, has no retries or failures, and is limited to small instances (≤ 8 tasks, ≤ 6 buckets) where enumeration is feasible. It shows that heuristics can be suboptimal; it does not bound the optimality gap of the main benchmark.
        </Alert>

        <div className="mt-3 grid gap-4 xl:grid-cols-[300px_1fr]">
          <div>
            <div className="grid grid-cols-2 gap-3">
              <NumberInput label="Atomic scenario seed" value={exactSeed} onChange={setExactSeed} min={1} max={9999} integer hint="Rebuilds the small instance" />
              <div className="flex flex-col justify-end">
                <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
                  <div className="section-label">Nodes explored</div>
                  <div className="tabular mt-0.5 text-[17px] font-semibold text-text">{exactSolution.nodesExplored.toLocaleString('en-US')}</div>
                </div>
              </div>
            </div>
            <div className="mt-3 rounded-lg border border-border bg-panel2 px-3 py-2">
              <div className="section-label mb-1">Scenario</div>
              <StatRow label="Buckets" value={exactScenario.periods} />
              <StatRow label="Tasks" value={exactScenario.tasks.length} />
              <StatRow label="Bucket capacities" value={exactScenario.bucketCapacity.join(' / ')} />
              <StatRow label="Overflow price" value={`${currency} ${atomicPrice}/M`} />
              <StatRow label="Violation penalty / task" value={`${currency} ${exactScenario.violationPenalty.toFixed(6)}`} />
            </div>
            <div className="mt-3">
              <div className="section-label mb-1">Tasks</div>
              <div className="overflow-auto rounded-lg border border-border">
                <table className="w-full border-collapse text-left">
                  <thead>
                    <tr>
                      <th className="th">Task</th>
                      <th className="th text-right">Arr.</th>
                      <th className="th text-right">Ddl.</th>
                      <th className="th text-right">Tokens</th>
                      <th className="th text-right">Pri.</th>
                    </tr>
                  </thead>
                  <tbody>
                    {exactScenario.tasks.map((t) => (
                      <tr key={t.id}>
                        <td className="td mono text-[11.5px]">{t.id}</td>
                        <td className="td tabular text-right">{t.arrival}</td>
                        <td className="td tabular text-right">{t.deadline}</td>
                        <td className="td tabular text-right">{formatInt(t.tokens)}</td>
                        <td className="td tabular text-right">{t.priority}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          </div>

          <div className="min-w-0">
            <div className="mb-2 flex flex-wrap items-center gap-2">
              <Badge tone="good">Exact optimum: {formatMoney(atomicFixed.cost, currency, 6)}</Badge>
              <span className="text-[11.5px] text-faint">
                overflow {formatInt(atomicFixed.overflowTokens)} tokens ({formatMoney(atomicFixed.overflowCost, currency, 6)}) · violations {atomicFixed.violations}
              </span>
            </div>
            <TableWrap>
              <table className="w-full min-w-[820px] border-collapse text-left">
                <thead>
                  <tr>
                    <th className="th">Solver</th>
                    <th className="th text-right">Total cost</th>
                    <th className="th text-right">Overflow tokens</th>
                    <th className="th text-right">Overflow cost</th>
                    <th className="th text-right">Violations</th>
                    <th className="th text-right">Gap vs exact total cost</th>
                    <th className="th">Assignment (task → bucket)</th>
                  </tr>
                </thead>
                <tbody>
                  {atomicRows.map((row, idx) => {
                    const gap = exactGapPct(row.solution.cost, exactSolution.cost);
                    return (
                      <tr key={row.id} className={row.optimal ? 'bg-good/5' : undefined}>
                        <td className="td">
                          <div className="flex flex-wrap items-center gap-1.5">
                            <span className="font-medium">{row.label}</span>
                            {row.optimal ? <Badge tone="good">Optimal reference</Badge> : <Badge tone="warn">Heuristic</Badge>}
                          </div>
                          {!row.optimal && idx === 1 ? <div className="text-[10.5px] text-faint">First heuristic: baseline-style greedy</div> : null}
                        </td>
                        <td className="td tabular text-right">{formatMoney(row.solution.cost, currency, 6)}</td>
                        <td className="td tabular text-right">{formatInt(row.solution.overflowTokens)}</td>
                        <td className="td tabular text-right">{formatMoney(row.solution.overflowCost, currency, 6)}</td>
                        <td className="td tabular text-right">{row.solution.violations}</td>
                        <td className={`td tabular text-right ${row.optimal ? 'text-good' : row.solution.cost > exactSolution.cost + 1e-9 ? 'text-bad' : 'text-good'}`}>
                          {row.optimal ? '0.0% (reference)' : gap === 'N/A' ? 'N/A' : row.solution.cost > exactSolution.cost + 1e-9 ? `+${gap}` : '0.0% (tied optimum)'}
                        </td>
                        <td className="td mono text-[11.5px]">
                          {row.solution.assignment.map((b, i) => `${exactScenario.tasks[i]!.id}:${b === null ? '—' : `B${b}`}`).join('  ')}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </TableWrap>
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
              Gap is computed on total atomic cost (overflow cost + violation penalty). “Tied optimum” means the heuristic reached the same minimum cost. The exact solver is used as a didactic reference only; a heuristic gap above zero demonstrates non-optimality, while zero here does not prove that heuristics are always optimal. Atomic objective weights are passed through for reproducibility but do not alter the atomic cost definition.
            </p>
          </div>
        </div>
      </Panel>

      <div className="mt-4">
        <Disclosure summary="Benchmark methodology and honest reporting notes">
          <ul className="list-disc space-y-1.5 pl-4">
            <li>All six algorithms run on identical scenarios per seed: same generated task population (or identical imported tasks), same bucket capacities, same failure events, same objective weights.</li>
            <li>Savings are computed per seed as FCFS estimated cost minus candidate estimated cost, then averaged. Relative savings are N/A when baseline cost is zero.</li>
            <li>Negative savings are retained in tables, charts and CSVs. They mean the candidate cost more than FCFS on overflow under this configuration.</li>
            <li>Mean, median, sample standard deviation (n−1), min and max are computed only from finite per-seed values. With one seed no variability estimate exists.</li>
            <li>Execution time is measured inside the worker on this device and varies between runs. It is excluded from all cost and objective comparisons.</li>
            <li>The multi-objective local search evaluates six deterministic parameter candidates; its runtime is intentionally higher than single-pass heuristics.</li>
            <li>Costs use illustrative, editable prices from Settings; they are estimates, not invoices or provider quotes.</li>
          </ul>
        </Disclosure>
      </div>
    </div>
  );
}
