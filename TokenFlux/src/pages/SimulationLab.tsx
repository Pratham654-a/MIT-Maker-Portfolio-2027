import { useEffect, useMemo, useRef, useState } from 'react';
import {
  Bookmark,
  Download,
  FlaskConical,
  GitCompare,
  Play,
  RotateCcw,
  Save,
  Square,
  Trash2,
  Upload,
} from 'lucide-react';
import { MAX_SEEDS, getAlgorithmBenchmark, pickSeedRun } from '../engine/benchmark';
import {
  benchmarkPerSeedCsv,
  benchmarkSummaryCsv,
  parseScenarioJson,
  scenarioToJson,
  sanitizeFilename,
} from '../engine/export';
import { formatMoney, formatNumber, formatPercent, formatSignedPercent, formatTokens } from '../engine/finance';
import { SCENARIO_PRESETS, materializeScenario } from '../engine/scenarios';
import { ALGORITHMS, algorithmInfo, type AlgorithmId } from '../engine/scheduler/model';
import { TASK_COUNT_OPTIONS } from '../engine/workload';
import { useExperiment, type SavedExperiment } from '../store/ExperimentContext';
import { downloadTextFile } from '../lib/download';
import { useSimulationWorker } from '../lib/useSimulationWorker';
import type { RouteId } from '../lib/useHashRoute';
import { CHART, ChartNote, SeriesChart, SignedBarChart, smartFormat } from '../components/charts';
import {
  Alert,
  Badge,
  EmptyState,
  Kpi,
  NumberInput,
  PageHeader,
  Panel,
  ProgressBar,
  SelectField,
  StatRow,
  TextField,
} from '../components/ui';

const ALGORITHM_OPTIONS = ALGORITHMS.map((a) => ({ value: a.id, label: a.label }));

function SeedsField({ seeds, onChange, hint }: { seeds: number[]; onChange: (next: number[]) => void; hint?: string }) {
  const [draft, setDraft] = useState(seeds.join(', '));
  const focusedRef = useRef(false);
  useEffect(() => {
    if (!focusedRef.current) setDraft(seeds.join(', '));
  }, [seeds]);
  const tokens = draft.split(/[\s,;]+/).filter(Boolean);
  const parsed = tokens.map((t) => Number(t));
  const invalid = tokens.some((t, i) => !/^\d+$/.test(t) || !Number.isFinite(parsed[i]) || (parsed[i] as number) <= 0);
  const tooMany = parsed.length > MAX_SEEDS;
  return (
    <div>
      <label className="field-label" htmlFor="seed-list">
        Random seeds (1–{MAX_SEEDS}, comma-separated)
      </label>
      <input
        id="seed-list"
        type="text"
        className="input mono"
        value={draft}
        onFocus={() => {
          focusedRef.current = true;
        }}
        onChange={(e) => {
          const next = e.target.value;
          setDraft(next);
          const parts = next.split(/[\s,;]+/).filter(Boolean);
          if (parts.length === 0 || parts.length > MAX_SEEDS) return;
          if (!parts.every((p) => /^\d+$/.test(p) && Number(p) > 0)) return;
          onChange([...new Set(parts.map((p) => Number(p)))]);
        }}
        onBlur={() => {
          focusedRef.current = false;
          setDraft(seeds.join(', '));
        }}
      />
      <p className="field-hint">
        {invalid
          ? 'Only positive whole numbers are accepted; invalid entries are ignored.'
          : tooMany
            ? `Use at most ${MAX_SEEDS} seeds. This edit has not been applied.`
            : (hint ?? 'Each seed regenerates the workload and failure rolls; algorithms share the workload within a seed.')}
      </p>
    </div>
  );
}

function factsFor(entry: SavedExperiment) {
  const b = entry.benchmark;
  if (!b) return null;
  const baseline = getAlgorithmBenchmark(b, 'fcfs');
  const candidates = b.algorithms.filter((a) => a.algorithm !== 'fcfs');
  const best = candidates.reduce((a, c) => (c.meanTotalCostSavings > a.meanTotalCostSavings ? c : a), candidates[0] ?? b.algorithms[0]!);
  return {
    baselineCost: baseline?.aggregates.totalEstimatedCost?.mean ?? null,
    baselineOverflow: baseline?.aggregates.overflowTokens?.mean ?? null,
    baselineOnTime: baseline?.aggregates.deadlineCompliance?.mean ?? null,
    bestLabel: best.label,
    bestSavings: best.meanTotalCostSavings,
    bestRelative: best.meanRelativeSavings,
    bestOverflow: best.aggregates.overflowTokens?.mean ?? 0,
    bestOnTime: best.aggregates.deadlineCompliance?.mean ?? null,
    runs: b.totalRuns,
  };
}

export default function SimulationLab({ onNavigate }: { onNavigate: (route: RouteId) => void }) {
  const {
    scenarioId,
    config,
    seeds,
    customTasks,
    pricing,
    benchmark,
    savedExperiments,
    applyPreset,
    updateExperiment,
    updateWorkload,
    setSeeds,
    setBenchmark,
    importScenario,
    saveExperiment,
    loadSavedExperiment,
    deleteSavedExperiment,
    toast,
  } = useExperiment();
  const worker = useSimulationWorker();
  const importRef = useRef<HTMLInputElement | null>(null);
  const [viewAlg, setViewAlg] = useState<AlgorithmId>('multi-objective');
  const [seedIndex, setSeedIndex] = useState(0);
  const [saveName, setSaveName] = useState(config.name);
  const [importErrors, setImportErrors] = useState<string[]>([]);
  const [compareIds, setCompareIds] = useState<string[]>([]);

  useEffect(() => {
    setSaveName(config.name);
  }, [config.name]);

  useEffect(() => {
    setViewAlg('multi-objective');
    setSeedIndex(0);
  }, [benchmark]);

  const currency = config.workload.currency;
  const presets = useMemo(() => SCENARIO_PRESETS.map((p) => ({ preset: p, preview: materializeScenario(p.id) })), []);
  const running = worker.progress.running;

  const run = async () => {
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
      if (out.cancelled) {
        toast(`Benchmark cancelled after ${out.totalRuns} of ${seeds.length * ALGORITHMS.length} runs. Partial results kept.`, 'warn');
      } else {
        toast(`Benchmark finished: ${out.totalRuns} runs across ${seeds.length} seed${seeds.length === 1 ? '' : 's'} in ${formatNumber(out.computeTimeMs, 0)} ms.`, 'success');
      }
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      if (message !== 'Worker terminated.') toast(`Benchmark failed: ${message}`, 'error');
    }
  };

  const handleImportScenario = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = '';
    if (!file) return;
    if (file.size > 500_000) {
      setImportErrors(['Scenario file exceeds the 500 KB limit.']);
      return;
    }
    try {
      const text = await file.text();
      const parsed = parseScenarioJson(text);
      if (!parsed.ok) {
        setImportErrors(parsed.errors.slice(0, 10));
        return;
      }
      setImportErrors([]);
      importScenario(parsed.scenario!);
      toast(`Imported scenario “${parsed.scenario!.name}”. Benchmark results were cleared; run again to compare.`, 'success');
    } catch (err) {
      setImportErrors([`Could not read file: ${err instanceof Error ? err.message : String(err)}`]);
    }
  };

  const exportScenario = () => {
    const json = scenarioToJson({
      name: config.name,
      workload: config.workload,
      events: config.events,
      weights: config.weights,
      pricing: { ...pricing, currency, overflowPricePerMillion: config.workload.overflowPricePerMillion, prepaidFixedCost: config.workload.prepaidFixedCost },
    });
    downloadTextFile(`${sanitizeFilename(config.name, 'tokenflux-scenario')}.tokenflux-scenario.json`, json, 'application/json;charset=utf-8');
    toast('Scenario exported as JSON (contains configuration and assumptions, never prompt text).', 'success');
  };

  const handleSave = () => {
    const name = saveName.trim() || config.name || 'Untitled experiment';
    saveExperiment(name);
    toast(`Added “${name}” to saved experiments${benchmark ? ' with its benchmark results' : ' (no benchmark attached yet)'}.`, 'success');
  };

  const toggleCompare = (id: string) => {
    setCompareIds((prev) => {
      if (prev.includes(id)) return prev.filter((x) => x !== id);
      if (prev.length >= 2) {
        toast('Comparison shows two experiments at a time. Unselect one first.', 'warn');
        return prev;
      }
      return [...prev, id];
    });
  };

  const compareEntries = compareIds
    .map((id) => savedExperiments.find((e) => e.id === id))
    .filter((e): e is SavedExperiment => Boolean(e));

  const selectedRun = benchmark ? pickSeedRun(benchmark, viewAlg, Math.min(seedIndex, Math.max(0, (benchmark.algorithms[0]?.perSeed.length ?? 0) - 1))) : undefined;
  const algViewInfo = benchmark ? getAlgorithmBenchmark(benchmark, viewAlg) : undefined;
  const bestOverall = useMemo(() => {
    if (!benchmark) return null;
    const c = benchmark.algorithms.filter((a) => a.algorithm !== 'fcfs');
    return c.reduce((a, b) => (b.meanTotalCostSavings > a.meanTotalCostSavings ? b : a), c[0] ?? benchmark.algorithms[0]!);
  }, [benchmark]);

  const bucketData = useMemo(() => {
    if (!selectedRun) return [];
    return selectedRun.buckets.map((b) => ({
      label: b.label,
      capacity: b.prepaidAvailable,
      incoming: b.incomingDemand,
      prepaidUsed: b.prepaidUsed,
      overflow: b.overflowTokens,
      cumOverflowCost: b.cumulativeOverflowCost,
      cumOverflowTokens: b.cumulativeOverflowTokens,
    }));
  }, [selectedRun]);

  const costData = useMemo(
    () =>
      benchmark
        ? benchmark.algorithms.map((a) => ({
            name: algorithmInfo(a.algorithm).short,
            totalCost: a.aggregates.totalEstimatedCost?.mean ?? 0,
            overflowCost: a.aggregates.overflowCost?.mean ?? 0,
          }))
        : [],
    [benchmark],
  );
  const savingsData = useMemo(
    () => (benchmark ? benchmark.algorithms.map((a) => ({ name: algorithmInfo(a.algorithm).short, savings: a.meanTotalCostSavings })) : []),
    [benchmark],
  );
  const complianceData = useMemo(
    () =>
      benchmark
        ? benchmark.algorithms.map((a) => ({
            name: algorithmInfo(a.algorithm).short,
            completion: (a.aggregates.completionRate?.mean ?? 0) * 100,
            onTime: (a.aggregates.deadlineCompliance?.mean ?? 0) * 100,
          }))
        : [],
    [benchmark],
  );
  const computeData = useMemo(
    () => (benchmark ? benchmark.algorithms.map((a) => ({ name: algorithmInfo(a.algorithm).short, ms: a.meanComputeTimeMs })) : []),
    [benchmark],
  );

  return (
    <div className="fade-in">
      <PageHeader
        title="Simulation Lab"
        description="Design an experiment from a preset or fine-tune it, then run all six scheduling algorithms on identical seeded scenarios in a background worker. Results are deterministic for a given configuration, seed list and task source."
        actions={
          <>
            <Badge tone={scenarioId === 'custom' ? 'warn' : 'accent'}>Scenario: {scenarioId === 'custom' ? 'Custom' : (SCENARIO_PRESETS.find((p) => p.id === scenarioId)?.name ?? scenarioId)}</Badge>
            <button type="button" className="btn btn-secondary btn-sm" onClick={exportScenario}>
              <Download size={13} /> Export scenario
            </button>
            <button type="button" className="btn btn-secondary btn-sm" onClick={() => importRef.current?.click()}>
              <Upload size={13} /> Import scenario
            </button>
            <input ref={importRef} type="file" accept=".json,application/json" className="hidden" onChange={handleImportScenario} aria-label="Import scenario JSON" />
          </>
        }
      />

      {importErrors.length > 0 ? (
        <div className="mb-4">
          <Alert tone="error" title="Scenario import rejected — current experiment was not changed" onDismiss={() => setImportErrors([])}>
            <ul className="mt-1 list-disc space-y-0.5 pl-4">
              {importErrors.map((e, i) => (
                <li key={i}>{e}</li>
              ))}
            </ul>
          </Alert>
        </div>
      ) : null}

      <Panel title="Research scenarios" subtitle="Presets are complete, deterministic configurations (workload generator, events, pricing and objective weights). Selecting one replaces the current experiment and clears any stale benchmark.">
        <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-4">
          {presets.map(({ preset, preview }) => {
            const active = scenarioId === preset.id;
            return (
              <button
                key={preset.id}
                type="button"
                onClick={() => applyPreset(preset.id)}
                aria-pressed={active}
                className={`flex cursor-pointer flex-col gap-1.5 rounded-xl border p-3.5 text-left transition-colors duration-150 ${
                  active ? 'border-accent bg-accentsoft' : 'border-border bg-panel2 hover:border-borderstrong hover:bg-panel3'
                }`}
              >
                <div className="flex items-start justify-between gap-2">
                  <span className="text-[13px] leading-snug font-semibold text-text">{preset.name}</span>
                  {active ? <Badge tone="accent">Active</Badge> : null}
                </div>
                <span className="text-[11px] font-medium tracking-wide text-accentstrong uppercase">{preset.tagline}</span>
                <p className="text-[11.5px] leading-relaxed text-muted">{preset.description}</p>
                <div className="mt-auto flex flex-wrap gap-1.5 pt-1">
                  <Badge>{preview.workload.taskCount.toLocaleString('en-US')} tasks</Badge>
                  <Badge>{preview.workload.periods} buckets</Badge>
                  <Badge>{formatTokens(preview.workload.totalCapacity)} prepaid</Badge>
                  {preview.events.length > 0 ? <Badge tone="warn">{preview.events.length} event{preview.events.length === 1 ? '' : 's'}</Badge> : null}
                </div>
              </button>
            );
          })}
          <div className="flex flex-col gap-1.5 rounded-xl border border-dashed border-borderstrong bg-panel2/40 p-3.5">
            <span className="text-[13px] font-semibold text-text">Custom experiment</span>
            <p className="text-[11.5px] leading-relaxed text-muted">
              Edit any parameter below or in the Workload Scheduler. Changes mark the scenario as custom without touching the presets.
            </p>
            <button type="button" className="btn btn-ghost btn-sm mt-auto self-start !px-0 text-accentstrong" onClick={() => onNavigate('scheduler')}>
              Open full workload editor →
            </button>
          </div>
        </div>
      </Panel>

      <div className="mt-4 grid gap-4 xl:grid-cols-[380px_1fr]">
        <Panel title="Run configuration" subtitle="Tune the current experiment, choose seeds and launch the benchmark in a worker.">
          <div className="grid grid-cols-2 gap-3">
            <div className="col-span-2">
              <TextField label="Experiment name" value={config.name} onChange={(v) => updateExperiment({ name: v })} maxLength={80} />
            </div>
            <NumberInput label="Seed" value={config.workload.seed} onChange={(v) => updateWorkload({ seed: v })} min={1} integer hint="Generator seed" />
            <SelectField
              label="Task count"
              value={String(config.workload.taskCount)}
              onChange={(v) => updateWorkload({ taskCount: Number(v) })}
              options={[
                ...TASK_COUNT_OPTIONS.map((n) => ({ value: String(n), label: n.toLocaleString('en-US') })),
                ...(TASK_COUNT_OPTIONS.includes(config.workload.taskCount as (typeof TASK_COUNT_OPTIONS)[number]) ? [] : [{ value: String(config.workload.taskCount), label: `${config.workload.taskCount.toLocaleString('en-US')}` }]),
              ]}
              hint="Imported tasks override this"
            />
            <NumberInput label="Total prepaid capacity" value={config.workload.totalCapacity} onChange={(v) => updateWorkload({ totalCapacity: v })} min={0} step={100000} suffix="tok" />
            <NumberInput label="Base failure rate" value={config.workload.failureRate} onChange={(v) => updateWorkload({ failureRate: v })} min={0} max={1} step={0.01} hint="Fraction per attempt" />
            <NumberInput label="Retry limit" value={config.workload.retryLimit} onChange={(v) => updateWorkload({ retryLimit: v })} min={0} max={10} integer />
            <NumberInput
              label="Simulated validation rejection rate"
              value={config.workload.validationFailureRate}
              onChange={(v) => updateWorkload({ validationFailureRate: v })}
              min={0}
              max={1}
              step={0.01}
              hint="Synthetic output reliability roll; 0 = off"
            />
            <NumberInput
              label="Validation retry limit"
              value={config.workload.validationRetryLimit}
              onChange={(v) => updateWorkload({ validationRetryLimit: v })}
              min={0}
              max={10}
              integer
            />
            <NumberInput
              label="Validation retry backoff"
              value={config.workload.validationRetryBackoff}
              onChange={(v) => updateWorkload({ validationRetryBackoff: v })}
              min={0}
              max={8}
              integer
              suffix="buckets"
            />
            <NumberInput label="Overflow price" value={config.workload.overflowPricePerMillion} onChange={(v) => updateWorkload({ overflowPricePerMillion: v })} min={0} step={0.5} suffix={`${currency}/M`} />
          </div>

          <div className="mt-3">
            <SeedsField seeds={seeds} onChange={setSeeds} />
          </div>

          <div className="mt-3 rounded-lg border border-border bg-panel2 px-3 py-2.5">
            <div className="section-label mb-1.5">Current experiment</div>
            <StatRow label="Task source" value={customTasks ? `Imported (${customTasks.length.toLocaleString('en-US')} tasks)` : `Generated · seed ${config.workload.seed}`} />
            <StatRow label="Horizon" value={`${config.workload.periods} buckets × ${config.workload.bucketHours}h`} />
            <StatRow label="Fixed utilisation" value={`${formatPercent(config.workload.fixedUtilisation)} reserved per bucket`} />
            <StatRow label="Failure events" value={config.events.length === 0 ? 'None' : `${config.events.length} (${config.events.map((e) => e.type).join(', ')})`} />
            <StatRow
              label="Simulated validation retries"
              value={
                config.workload.validationFailureRate > 0
                  ? `${formatPercent(config.workload.validationFailureRate)} rejection rate · ${config.workload.validationRetryLimit} retries · ${config.workload.validationRetryBackoff}-bucket base backoff`
                  : 'Off'
              }
            />
            <StatRow label="Planned benchmark runs" value={`${seeds.length} seed${seeds.length === 1 ? '' : 's'} × ${ALGORITHMS.length} algorithms = ${seeds.length * ALGORITHMS.length}`} />
          </div>

          {running ? (
            <div className="mt-3 flex flex-col gap-2" role="status" aria-live="polite">
              <ProgressBar value={worker.progress.completed} max={Math.max(1, worker.progress.total)} label={worker.progress.message || 'Running benchmark…'} />
              <div className="flex items-center justify-between gap-2">
                <span className="tabular text-[11.5px] text-muted">
                  {worker.progress.completed} / {worker.progress.total} algorithm runs complete
                </span>
                <button type="button" className="btn btn-danger btn-sm" onClick={worker.cancel}>
                  <Square size={12} /> Cancel run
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
            <button type="button" className="btn btn-primary" onClick={run} disabled={running}>
              <Play size={14} /> {running ? 'Benchmark running…' : benchmark ? 'Run benchmark again' : 'Run benchmark'}
            </button>
            {benchmark ? (
              <button
                type="button"
                className="btn btn-secondary"
                onClick={() => {
                  setBenchmark(null);
                  toast('Cleared the current benchmark results.', 'info');
                }}
                disabled={running}
              >
                <RotateCcw size={14} /> Clear results
              </button>
            ) : null}
          </div>
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            The benchmark runs in a Web Worker. Cancelling stops after the current algorithm run; results from fully completed seeds are kept and clearly marked as partial. Measured compute times depend on this device and load.
          </p>
        </Panel>

        <div className="flex min-w-0 flex-col gap-4">
          {!benchmark ? (
            <Panel title="Results" subtitle="No benchmark results in memory for the current configuration.">
              <EmptyState
                icon={<FlaskConical size={26} />}
                title="Run the benchmark to populate the lab"
                description="All six algorithms will execute on the same seeded workload, capacity profile, failure events and objective weights. You will get per-bucket timelines, cost and overflow comparisons, signed savings versus FCFS and per-seed exports."
                action={
                  <button type="button" className="btn btn-primary" onClick={run} disabled={running}>
                    <Play size={14} /> Run benchmark now
                  </button>
                }
              />
            </Panel>
          ) : (
            <>
              {benchmark.cancelled ? (
                <Alert tone="warn" title="Partial results — benchmark was cancelled">
                  Completed {benchmark.totalRuns} of {seeds.length * ALGORITHMS.length} planned algorithm runs ({benchmark.computeTimeMs.toFixed(0)} ms). Only seeds whose six runs finished are included in the aggregates; treat comparisons as incomplete.
                </Alert>
              ) : null}

              <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
                <Kpi
                  label="FCFS minus lowest-spend alternative"
                  value={`${(bestOverall?.meanTotalCostSavings ?? 0) > 0 ? '+' : ''}${formatMoney(bestOverall?.meanTotalCostSavings ?? 0, currency)}`}
                  sub={`${bestOverall?.label ?? '—'} · ${formatSignedPercent(bestOverall?.meanRelativeSavings ?? null)} relative · may reflect fewer completions`}
                  provenance="simulated"
                  tone={(bestOverall?.meanTotalCostSavings ?? 0) > 1e-9 ? 'good' : (bestOverall?.meanTotalCostSavings ?? 0) < -1e-9 ? 'bad' : 'default'}
                />
                <Kpi label="Runs completed" value={`${benchmark.totalRuns} / ${seeds.length * ALGORITHMS.length}`} sub={`${seeds.length} seed${seeds.length === 1 ? '' : 's'} · ${benchmark.taskSource} workload · ${benchmark.taskCount.toLocaleString('en-US')} tasks`} provenance="simulated" />
                <Kpi label="Demand vs available capacity" value={`${formatTokens(benchmark.scenarioStats.totalDemandTokens)} / ${formatTokens(benchmark.scenarioStats.totalAvailable)}`} sub={benchmark.scenarioStats.spikeAdjustedTaskCount > 0 ? `${benchmark.scenarioStats.spikeAdjustedTaskCount} task(s) inflated by demand spikes` : 'Available prepaid after fixed utilisation and events'} provenance="simulated" />
                <Kpi label="Benchmark wall time" value={`${formatNumber(benchmark.computeTimeMs, 0)} ms`} sub="Measured in the worker on this device; will vary by hardware" provenance="measured" />
              </div>

              <Panel
                title="Selected run timeline"
                subtitle={selectedRun ? `${algViewInfo?.label ?? viewAlg} · seed ${selectedRun.seed} · objective ${formatNumber(selectedRun.objectiveTotal, 4)} · compute ${formatNumber(selectedRun.metrics.computeTimeMs, 2)} ms` : 'Select an algorithm and seed.'}
                actions={
                  <div className="flex min-w-0 max-w-full flex-wrap items-center gap-2">
                    <select aria-label="Timeline algorithm" className="input w-full cursor-pointer py-1 text-[12px] sm:w-auto" value={viewAlg} onChange={(e) => setViewAlg(e.target.value as AlgorithmId)}>
                      {ALGORITHM_OPTIONS.map((o) => (
                        <option key={o.value} value={o.value}>
                          {o.label}
                        </option>
                      ))}
                    </select>
                    <select aria-label="Timeline seed" className="input w-auto cursor-pointer py-1 text-[12px]" value={Math.min(seedIndex, Math.max(0, (benchmark.algorithms[0]?.perSeed.length ?? 0) - 1))} onChange={(e) => setSeedIndex(Number(e.target.value))}>
                      {benchmark.algorithms[0]?.perSeed.map(({ seed: s }, i) => (
                        <option key={s} value={i}>
                          seed {s}
                        </option>
                      ))}
                    </select>
                  </div>
                }
              >
                {selectedRun ? (
                  <>
                    <SeriesChart
                      data={bucketData}
                      xKey="label"
                      height={290}
                      valueFormatter={(v) => formatTokens(v)}
                      yFormatter={(v) => formatTokens(v)}
                      series={[
                        { key: 'prepaidUsed', label: 'Scheduled from prepaid', color: CHART.accent, kind: 'bar', stackId: 'sched' },
                        { key: 'overflow', label: 'Scheduled as overflow', color: CHART.bad, kind: 'bar', stackId: 'sched' },
                        { key: 'capacity', label: 'Available prepaid capacity', color: CHART.warn, kind: 'line' },
                        { key: 'incoming', label: 'Incoming demand (arrivals)', color: CHART.cyan, kind: 'line', strokeDasharray: '4 3' },
                      ]}
                    />
                    <div className="mt-2 flex flex-wrap gap-x-5 gap-y-1 text-[11.5px] text-muted">
                      <span>Prepaid used: <span className="tabular font-medium text-text">{formatTokens(selectedRun.metrics.prepaidUsed)}</span></span>
                      <span>Overflow: <span className="tabular font-medium text-text">{formatTokens(selectedRun.metrics.overflowTokens)}</span></span>
                      <span>Unused prepaid: <span className="tabular font-medium text-text">{formatTokens(selectedRun.metrics.unusedPrepaid)}</span></span>
                      <span>On-time: <span className="tabular font-medium text-text">{formatPercent(selectedRun.metrics.deadlineCompliance)}</span></span>
                      <span>Failures: <span className="tabular font-medium text-text">{selectedRun.metrics.totalFailures}</span></span>
                    </div>
                  </>
                ) : (
                  <p className="text-[12.5px] text-muted">No run available for this selection.</p>
                )}
              </Panel>

              <div className="grid gap-4 xl:grid-cols-2">
                <Panel title="Mean estimated cost by algorithm" subtitle={`Mean across ${benchmark.algorithms[0]?.perSeed.length ?? 0} complete seeds · fixed prepaid ${formatMoney(benchmark.scenarioStats.totalPrepaidCost, currency, 2)} + overflow.`}>
                  <SeriesChart
                    data={costData}
                    xKey="name"
                    height={240}
                    valueFormatter={(v) => formatMoney(v, currency)}
                    yFormatter={(v) => `${currency} ${smartFormat(v)}`}
                    series={[
                      { key: 'totalCost', label: 'Mean estimated total cost', color: CHART.accent, kind: 'bar' },
                      { key: 'overflowCost', label: 'Mean overflow cost', color: CHART.bad, kind: 'bar' },
                    ]}
                  />
                  <ChartNote>Estimated with illustrative user-editable prices. Lower is better. Fixed prepaid cost is identical for every algorithm; only overflow expenditure differs.</ChartNote>
                </Panel>
                <Panel title="Mean cost savings vs FCFS" subtitle="Signed: green bars are savings, red bars are extra cost. Negative values are never hidden.">
                  <SignedBarChart data={savingsData} xKey="name" valueKey="savings" name="Mean saving vs FCFS" height={240} valueFormatter={(v) => formatMoney(v, currency)} />
                  <ChartNote>Computed per seed as FCFS estimated cost minus candidate estimated cost, then averaged across seeds. Relative savings are N/A when the baseline cost is zero.</ChartNote>
                </Panel>
                <Panel title="Completion and on-time compliance" subtitle="Mean percentages across seeds (higher is better).">
                  <SeriesChart
                    data={complianceData}
                    xKey="name"
                    height={240}
                    valueFormatter={(v) => `${v.toFixed(1)}%`}
                    yFormatter={(v) => `${v.toFixed(0)}%`}
                    series={[
                      { key: 'completion', label: 'Completion rate', color: CHART.cyan, kind: 'bar' },
                      { key: 'onTime', label: 'On-time compliance', color: CHART.good, kind: 'bar' },
                    ]}
                  />
                  <ChartNote>On-time compliance counts every task, including failed and deferred tasks as violations. Completion counts tasks that finished, even if late.</ChartNote>
                </Panel>
                <Panel title="Mean algorithm compute time" subtitle="Measured wall-clock execution inside the worker. Not part of cost; varies with device, task count and load." actions={<Badge tone="cyan">Measured</Badge>}>
                  <SeriesChart
                    data={computeData}
                    xKey="name"
                    height={240}
                    legend={false}
                    valueFormatter={(v) => `${v.toFixed(2)} ms`}
                    yFormatter={(v) => `${v.toFixed(1)} ms`}
                    series={[{ key: 'ms', label: 'Mean measured compute time', color: CHART.cyan, kind: 'bar' }]}
                  />
                  <ChartNote>
                    The multi-objective algorithm evaluates six candidate parameter configurations, so it is intentionally slower than single-pass heuristics. Timing is not used in the objective (which uses a deterministic candidate-count proxy).
                  </ChartNote>
                </Panel>
              </div>

              <Panel title="Algorithm summary" subtitle={`Mean values across ${benchmark.algorithms[0]?.perSeed.length ?? 0} complete seeds · ${benchmark.taskSource} workload · hover a column for exact definition in Methodology.`}>
                <div className="overflow-x-auto rounded-lg border border-border">
                  <table className="w-full min-w-[1040px] border-collapse text-left">
                    <thead>
                      <tr>
                        <th className="th">Algorithm</th>
                        <th className="th text-right">Mean cost</th>
                        <th className="th text-right">Savings vs FCFS</th>
                        <th className="th text-right">Relative savings</th>
                        <th className="th text-right">Overflow tokens</th>
                        <th className="th text-right">Unused prepaid</th>
                        <th className="th text-right">Completion</th>
                        <th className="th text-right">On-time</th>
                        <th className="th text-right">Mean wait (buckets)</th>
                        <th className="th text-right">Failed tasks</th>
                        <th className="th text-right">Objective</th>
                        <th className="th text-right">Mean compute</th>
                      </tr>
                    </thead>
                    <tbody>
                      {benchmark.algorithms.map((a) => {
                        const isBase = a.algorithm === 'fcfs';
                        const lowest = !isBase && bestOverall && Math.abs(a.meanTotalCostSavings - bestOverall.meanTotalCostSavings) <= 1e-12;
                        return (
                          <tr key={a.algorithm} className={lowest ? 'bg-accentsoft/40' : undefined}>
                            <td className="td">
                              <div className="flex flex-wrap items-center gap-1.5">
                                <span className="font-medium">{a.label}</span>
                                {isBase ? <Badge>Baseline</Badge> : null}
                                {lowest ? <Badge>Lowest candidate spend</Badge> : null}
                              </div>
                            </td>
                            <td className="td tabular text-right">{formatMoney(a.aggregates.totalEstimatedCost?.mean, currency)}</td>
                            <td className={`td tabular text-right ${a.meanTotalCostSavings < -1e-12 ? 'text-bad' : a.meanTotalCostSavings > 1e-12 ? 'text-good' : ''}`}>
                              {isBase ? '—' : `${a.meanTotalCostSavings > 0 ? '+' : ''}${formatMoney(a.meanTotalCostSavings, currency)}`}
                            </td>
                            <td className="td tabular text-right">{isBase ? '—' : formatSignedPercent(a.meanRelativeSavings)}</td>
                            <td className="td tabular text-right">{formatTokens(a.aggregates.overflowTokens?.mean)}</td>
                            <td className="td tabular text-right">{formatTokens(a.aggregates.unusedPrepaid?.mean)}</td>
                            <td className="td tabular text-right">{formatPercent(a.aggregates.completionRate?.mean)}</td>
                            <td className="td tabular text-right">{formatPercent(a.aggregates.deadlineCompliance?.mean)}</td>
                            <td className="td tabular text-right">{formatNumber(a.aggregates.meanWaitingBuckets?.mean, 2)}</td>
                            <td className="td tabular text-right">{formatNumber(a.aggregates.permanentlyFailedTasks?.mean, 1)}</td>
                            <td className="td tabular text-right">{formatNumber(a.meanObjectiveTotal, 4)}</td>
                            <td className="td tabular text-right">{formatNumber(a.meanComputeTimeMs, 2)} ms</td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
                <div className="mt-3 flex flex-wrap gap-2">
                  <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadTextFile('tokenflux-benchmark-per-seed.csv', benchmarkPerSeedCsv(benchmark), 'text/csv;charset=utf-8')}>
                    <Download size={13} /> Per-seed CSV
                  </button>
                  <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadTextFile('tokenflux-benchmark-summary.csv', benchmarkSummaryCsv(benchmark), 'text/csv;charset=utf-8')}>
                    <Download size={13} /> Aggregated CSV
                  </button>
                  <button type="button" className="btn btn-secondary btn-sm" onClick={() => onNavigate('reports')}>
                    Build research report →
                  </button>
                </div>
                <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
                  CSV text cells are prefixed with an apostrophe when they begin with spreadsheet formula characters (= + - @ tab CR) to prevent formula injection. Numbers keep their sign and stay numeric.
                </p>
              </Panel>
            </>
          )}

          <Panel
            title="Scenario library"
            subtitle="Saved experiments live in this browser’s local storage with their configuration and benchmark snapshot. Prompt text is never saved. Up to 20 entries."
            actions={<Badge tone="neutral">{savedExperiments.length} saved</Badge>}
          >
            <div className="flex flex-wrap items-end gap-2">
              <div className="min-w-[220px] flex-1">
                <TextField label="Save current experiment as" value={saveName} onChange={setSaveName} placeholder={config.name} maxLength={80} hint="Stores configuration, seeds, seed list, pricing and current benchmark (if any)." />
              </div>
              <button type="button" className="btn btn-primary" onClick={handleSave}>
                <Save size={14} /> Save snapshot
              </button>
            </div>

            {savedExperiments.length === 0 ? (
              <p className="mt-3 rounded-lg border border-dashed border-borderstrong bg-panel2/50 px-3 py-5 text-center text-[12.5px] text-muted">
                No saved experiments yet. Save one after running a benchmark to reload, export or compare it later.
              </p>
            ) : (
              <div className="mt-3 overflow-x-auto rounded-lg border border-border">
                <table className="w-full min-w-[760px] border-collapse text-left">
                  <thead>
                    <tr>
                      <th className="th">Saved experiment</th>
                      <th className="th">Configuration</th>
                      <th className="th text-right">Seeds</th>
                      <th className="th">Benchmark</th>
                      <th className="th text-right">Actions</th>
                    </tr>
                  </thead>
                  <tbody>
                    {savedExperiments.map((entry) => {
                      const f = factsFor(entry);
                      const selectedForCompare = compareIds.includes(entry.id);
                      return (
                        <tr key={entry.id} className={selectedForCompare ? 'bg-accentsoft/40' : undefined}>
                          <td className="td">
                            <div className="flex items-center gap-1.5">
                              <Bookmark size={12} className="text-faint" />
                              <span className="font-medium">{entry.name}</span>
                            </div>
                            <div className="text-[11px] text-faint">{new Date(entry.savedAt).toLocaleString()}</div>
                          </td>
                          <td className="td text-[11.5px] text-muted">
                            {entry.config.workload.taskCount.toLocaleString('en-US')} tasks · {entry.config.workload.periods} buckets · {formatTokens(entry.config.workload.totalCapacity)} prepaid
                            {entry.config.events.length > 0 ? ` · ${entry.config.events.length} event${entry.config.events.length === 1 ? '' : 's'}` : ''}
                          </td>
                          <td className="td tabular text-right">{entry.seeds.length}</td>
                          <td className="td text-[11.5px]">
                            {f ? (
                              <span>
                                Lowest-spend alternative: <span className="font-medium text-text">{f.bestLabel}</span>{' '}
                                <span className={f.bestSavings < -1e-12 ? 'text-bad' : f.bestSavings > 1e-12 ? 'text-good' : 'text-muted'}>
                                  ({f.bestSavings > 0 ? '+' : ''}
                                  {formatMoney(f.bestSavings, entry.config.workload.currency)})
                                </span>
                              </span>
                            ) : (
                              <span className="text-faint">No benchmark attached</span>
                            )}
                          </td>
                          <td className="td">
                            <div className="flex flex-wrap justify-end gap-1.5">
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                onClick={() => {
                                  if (loadSavedExperiment(entry.id)) toast(`Loaded “${entry.name}”.`, 'success');
                                }}
                              >
                                Load
                              </button>
                              <button
                                type="button"
                                className="btn btn-secondary btn-sm"
                                onClick={() => {
                                  downloadTextFile(`${sanitizeFilename(entry.name, 'tokenflux-scenario')}.tokenflux-scenario.json`, scenarioToJson({ name: entry.name, workload: entry.config.workload, events: entry.config.events, weights: entry.config.weights, pricing: entry.pricing }), 'application/json;charset=utf-8');
                                  toast('Saved scenario exported as JSON.', 'success');
                                }}
                              >
                                Export
                              </button>
                              <button type="button" className={`btn btn-sm ${selectedForCompare ? 'btn-primary' : 'btn-secondary'}`} onClick={() => toggleCompare(entry.id)} aria-pressed={selectedForCompare}>
                                <GitCompare size={12} /> {selectedForCompare ? 'Selected' : 'Compare'}
                              </button>
                              <button
                                type="button"
                                className="btn btn-danger btn-sm"
                                onClick={() => {
                                  deleteSavedExperiment(entry.id);
                                  setCompareIds((prev) => prev.filter((x) => x !== entry.id));
                                }}
                                aria-label={`Delete saved experiment ${entry.name}`}
                              >
                                <Trash2 size={12} />
                              </button>
                            </div>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}

            {compareEntries.length > 0 ? (
              <div className="mt-4">
                <div className="mb-2 flex items-center gap-2">
                  <GitCompare size={14} className="text-accentstrong" />
                  <h3 className="text-[13px] font-semibold text-text">Saved experiment comparison</h3>
                  <Badge tone="neutral">{compareEntries.length} of 2 selected</Badge>
                </div>
                {compareEntries.length < 2 ? (
                  <p className="rounded-lg border border-dashed border-borderstrong bg-panel2/50 px-3 py-3 text-[12px] text-muted">Select one more saved experiment with “Compare” to see a side-by-side table.</p>
                ) : (
                  <div className="overflow-x-auto rounded-lg border border-border">
                    <table className="w-full min-w-[620px] border-collapse text-left">
                      <thead>
                        <tr>
                          <th className="th">Metric</th>
                          {compareEntries.map((e) => (
                            <th key={e.id} className="th">{e.name}</th>
                          ))}
                        </tr>
                      </thead>
                      <tbody>
                        {(
                          [
                            ['Configuration', (e) => `${e.config.workload.taskCount.toLocaleString('en-US')} tasks · ${e.config.workload.periods} buckets · ${formatTokens(e.config.workload.totalCapacity)} prepaid`],
                            ['Events / fixed utilisation', (e) => `${e.config.events.length} event(s) · ${formatPercent(e.config.workload.fixedUtilisation)} reserved`],
                            ['Failure rate / retry limit', (e) => `${formatPercent(e.config.workload.failureRate)} · ${e.config.workload.retryLimit} retries`],
                            ['Objective weights (overflow / deadline / priority)', (e) => `${e.config.weights.overflowCost} / ${e.config.weights.deadlineViolations} / ${e.config.weights.priorityDelay}`],
                            ['Seeds', (e) => `${e.seeds.length} seed(s): ${e.seeds.join(', ')}`],
                            ['Benchmark status', (e) => (e.benchmark ? `${e.benchmark.totalRuns} runs · ${e.benchmark.cancelled ? 'partial (cancelled)' : 'complete'}` : 'Not run')],
                            ['FCFS baseline mean cost', (e, f) => (f ? formatMoney(f.baselineCost, e.config.workload.currency) : 'N/A')],
                            ['FCFS mean overflow tokens', (_e, f) => (f ? formatTokens(f.baselineOverflow) : 'N/A')],
                            ['FCFS on-time compliance', (_e, f) => (f ? formatPercent(f.baselineOnTime) : 'N/A')],
                            ['Lowest-spend alternative (vs FCFS)', (_e, f) => (f ? f.bestLabel : 'N/A')],
                            ['Best mean saving vs FCFS', (e, f) => (f ? `${f.bestSavings > 0 ? '+' : ''}${formatMoney(f.bestSavings, e.config.workload.currency)} (${formatSignedPercent(f.bestRelative)})` : 'N/A')],
                            ['Lowest-spend alternative mean overflow tokens', (_e, f) => (f ? formatTokens(f.bestOverflow) : 'N/A')],
                            ['Lowest-spend alternative on-time compliance', (_e, f) => (f ? formatPercent(f.bestOnTime) : 'N/A')],
                            ['Overflow price assumption', (e) => `${e.config.workload.currency} ${e.config.workload.overflowPricePerMillion}/M · fixed ${formatMoney(e.config.workload.prepaidFixedCost, e.config.workload.currency, 2)}`],
                          ] as [string, (e: SavedExperiment, f: ReturnType<typeof factsFor>) => string][]
                        ).map(([label, fn]) => (
                          <tr key={label}>
                            <td className="td text-muted">{label}</td>
                            {compareEntries.map((e) => (
                              <td key={e.id} className="td tabular font-medium text-text">
                                {fn(e, factsFor(e))}
                              </td>
                            ))}
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                )}
                <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
                  Comparisons are descriptive only: different configurations, seeds or task sources are not controlled experiments. To compare algorithms fairly, use the Algorithm Benchmarks page where every algorithm shares identical scenarios.
                </p>
              </div>
            ) : null}
          </Panel>
        </div>
      </div>
    </div>
  );
}
