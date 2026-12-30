import { lazy, Suspense, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  ArrowRight,
  BarChart3,
  BookOpen,
  CheckCircle2,
  FlaskConical,
  GitCompareArrows,
  Lightbulb,
  Play,
  RefreshCw,
  Sparkles,
} from 'lucide-react';
import { copyToClipboard } from '../lib/download';
import { getAlgorithmBenchmark } from '../engine/benchmark';
import { algorithmInfo } from '../engine/scheduler/model';
import { runAlgorithm } from '../engine/scheduler/algorithms';
import { buildComparisonReport, formatComparisonDelta } from '../engine/comparison';
import { buildScenario } from '../engine/scenarioBuild';
import { describeConfig } from '../engine/scenarios';
import { ENGINE_VERSION, SIMULATION_LABEL } from '../engine/version';
import {
  formatMoney,
  formatMoneyFixed,
  formatNumber,
  formatPercent,
  formatSignedPercent,
  formatTokens,
} from '../engine/finance';
import { sanitizeConfig, summarizeWorkload } from '../engine/workload';
import { useExperiment } from '../store/ExperimentContext';
import { useSimulationWorker } from '../lib/useSimulationWorker';
import type { RouteId } from '../lib/useHashRoute';
import { SeriesChart, SignedBarChart, CHART, smartFormat } from '../components/charts';
import { Badge, EmptyState, Kpi, PageHeader, Panel, ProgressBar, Segmented, StatRow } from '../components/ui';
const InteractiveDemo = lazy(() => import('../components/InteractiveDemo').then(module => ({ default: module.InteractiveDemo })));

const EPS = 1e-12;

function signedMoney(value: number | null | undefined, currency: string): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  const sign = value > EPS ? '+' : value < -EPS ? '−' : '';
  return `${sign}${formatMoney(Math.abs(value), currency)}`;
}

function signedTokens(value: number | null | undefined): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  const sign = value > 0.5 ? '+' : value < -0.5 ? '−' : '';
  return `${sign}${formatTokens(Math.abs(Math.round(value)))}`;
}

function signedCount(value: number | null | undefined): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  const sign = value > 0 ? '+' : value < 0 ? '−' : '';
  return `${sign}${formatNumber(Math.abs(value), 0)}`;
}

function signedPp(fraction: number | null | undefined): string {
  if (fraction === null || fraction === undefined || !Number.isFinite(fraction)) return 'N/A';
  const pp = fraction * 100;
  const sign = pp > EPS ? '+' : pp < -EPS ? '−' : '';
  return `${sign}${Math.abs(pp).toFixed(2)} pp`;
}

function MetricBox({
  label,
  value,
  sub,
  tone = 'default',
}: {
  label: string;
  value: string;
  sub?: string;
  tone?: 'default' | 'good' | 'bad' | 'warn';
}) {
  const toneCls = tone === 'good' ? 'text-good' : tone === 'bad' ? 'text-bad' : tone === 'warn' ? 'text-warn' : 'text-text';
  return (
    <div className="rounded-lg border border-border bg-panel2 px-3 py-2.5">
      <div className="text-[10.5px] font-medium tracking-wide text-faint uppercase">{label}</div>
      <div className={`tabular mt-0.5 text-[16px] leading-tight font-semibold ${toneCls}`}>{value}</div>
      {sub ? <div className="mt-0.5 text-[11px] leading-snug text-muted">{sub}</div> : null}
    </div>
  );
}

type ChartMode = 'cost' | 'overflow' | 'capacity';

export default function Overview({ onNavigate }: { onNavigate: (route: RouteId) => void }) {
  const { config, customTasks, benchmark, setBenchmark, promptStats, toast } = useExperiment();
  const [demoOpen, setDemoOpen] = useState(false);
  const [chartMode, setChartMode] = useState<ChartMode>('cost');
  const [showBaseline, setShowBaseline] = useState(true);
  const [showOptimised, setShowOptimised] = useState(true);

  // ---------------------------------------------------------------------------
  // First-launch (and empty-memory) deterministic synthetic sample benchmark.
  // Runs in the Web Worker; never overwrites saved experiments or the stored config.
  // ---------------------------------------------------------------------------
  const { progress: autoProgress, runBenchmarkJob } = useSimulationWorker();
  const [autoState, setAutoState] = useState<'idle' | 'running' | 'error'>('idle');
  const [autoError, setAutoError] = useState<string | null>(null);
  const [autoAttempt, setAutoAttempt] = useState(0);
  const mountedRef = useRef(true);
  const benchmarkRef = useRef(benchmark);
  benchmarkRef.current = benchmark;
  const lastAutoKeyRef = useRef<string | null>(null);

  const tasksKey = customTasks ? `imported:${customTasks.length}:${customTasks[0]?.id ?? ''}:${customTasks[customTasks.length - 1]?.id ?? ''}` : 'generated';
  const autoKey = useMemo(
    () =>
      JSON.stringify({
        workload: config.workload,
        events: config.events,
        weights: config.weights,
        tasks: tasksKey,
        attempt: autoAttempt,
      }),
    [config.workload, config.events, config.weights, tasksKey, autoAttempt],
  );

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
      lastAutoKeyRef.current = null;
    };
  }, []);

  useEffect(() => {
    if (benchmark) return;
    if (lastAutoKeyRef.current === autoKey) return;
    lastAutoKeyRef.current = autoKey;
    setAutoState('running');
    setAutoError(null);
    runBenchmarkJob({
      config: sanitizeConfig(config.workload),
      customTasks: customTasks && customTasks.length > 0 ? customTasks : null,
      events: config.events,
      weights: config.weights,
      seeds: [config.workload.seed],
    })
      .then((result) => {
        if (!mountedRef.current) return;
        if (lastAutoKeyRef.current !== autoKey) return;
        if (benchmarkRef.current !== null) return;
        setBenchmark(result);
        setAutoState('idle');
        toast('Overview ready. One seed evaluated locally. Saved experiments are unchanged.', 'info');
      })
      .catch((err: unknown) => {
        if (!mountedRef.current) return;
        if (lastAutoKeyRef.current !== autoKey) return;
        const message = err instanceof Error ? err.message : String(err);
        if (message === 'Worker terminated.') return;
        setAutoError(message);
        setAutoState('error');
      });
  }, [autoKey, benchmark, config.workload, config.events, config.weights, customTasks, runBenchmarkJob, setBenchmark, toast]);

  const retryAuto = () => {
    setAutoError(null);
    setAutoState('running');
    setAutoAttempt((n) => n + 1);
  };

  // ---------------------------------------------------------------------------
  // Derived dashboard data from the actual benchmark + a real deterministic
  // comparison of the best mean saver vs FCFS on the identical prepared scenario.
  // ---------------------------------------------------------------------------
  const scenario = useMemo(
    () => buildScenario(config.workload, customTasks, config.events),
    [config.workload, config.events, customTasks],
  );

  const best = useMemo(() => {
    if (!benchmark) return null;
    const candidates = benchmark.algorithms.filter((a) => a.algorithm !== 'fcfs');
    const pool = candidates.length > 0 ? candidates : benchmark.algorithms;
    if (pool.length === 0) return null;
    return pool.reduce((a, b) => (b.meanTotalCostSavings > a.meanTotalCostSavings ? b : a), pool[0]!);
  }, [benchmark]);

  const comparison = useMemo(() => {
    if (!benchmark || !best) return null;
    return buildComparisonReport({
      scenario,
      algorithm: best.algorithm,
      weights: config.weights,
      scenarioName: config.name,
      seed: config.workload.seed,
      taskSource: customTasks ? 'imported' : 'generated',
    });
  }, [benchmark, best, scenario, config.weights, config.name, config.workload.seed, customTasks]);

  const recovered = useMemo(() => {
    if (!best || best.algorithm === 'fcfs') return { tokens: 0, tasksMoved: 0 };
    const res = runAlgorithm(best.algorithm, scenario, { includeDetails: false, weights: config.weights, rescueExpiring: true });
    return { tokens: res.rescue?.tokens ?? 0, tasksMoved: res.rescue?.tasksMoved ?? 0 };
  }, [best, scenario, config.weights]);

  const workloadSummary = useMemo(() => summarizeWorkload(scenario.tasks, scenario.config.periods), [scenario]);

  const benchmarkInsights = useMemo(() => {
    if (!benchmark) return null;
    const baseline = getAlgorithmBenchmark(benchmark, 'fcfs');
    const candidates = benchmark.algorithms.filter((a) => a.algorithm !== 'fcfs');
    const pool = candidates.length > 0 ? candidates : benchmark.algorithms;
    if (pool.length === 0) return null;
    const bestSaver = pool.reduce((a, b) => (b.meanTotalCostSavings > a.meanTotalCostSavings ? b : a), pool[0]!);
    const baselineCost = baseline?.aggregates.totalEstimatedCost?.mean ?? null;
    const baselineOverflow = baseline?.aggregates.overflowTokens?.mean ?? 0;
    const baselineUnused = baseline?.aggregates.unusedPrepaid?.mean ?? 0;
    const baselineOnTime = baseline?.aggregates.deadlineCompliance?.mean ?? null;
    const bestOnTime = bestSaver.aggregates.deadlineCompliance?.mean ?? null;
    const available = benchmark.scenarioStats.totalAvailable;
    const overflowShare = available > 0 ? baselineOverflow / available : 0;
    const unusedShare = available > 0 ? baselineUnused / available : 0;
    const recs: { tone: 'info' | 'warn' | 'good'; title: string; text: string }[] = [];

    if (available === 0) {
      recs.push({
        tone: 'warn',
        title: 'No usable prepaid capacity',
        text: 'Every bucket has zero available prepaid tokens (capacity is zero, fully reserved, or exhausted by an event). All consumed tokens are therefore charged as overflow under every algorithm.',
      });
    } else if (overflowShare > 0.02) {
      recs.push({
        tone: 'warn',
        title: 'Overflow is material',
        text: `FCFS overflows ${formatTokens(baselineOverflow)} tokens on average (${formatPercent(overflowShare)} of available prepaid capacity). The lowest-spend alternative shown is ${bestSaver.label} with ${formatTokens(bestSaver.aggregates.overflowTokens?.mean ?? 0)} overflow tokens on average.`,
      });
    } else {
      recs.push({
        tone: 'good',
        title: 'Prepaid capacity broadly covers demand',
        text: `FCFS overflow averages only ${formatTokens(baselineOverflow)} tokens (${formatPercent(overflowShare)} of available prepaid capacity). Cost differences between algorithms are correspondingly small.`,
      });
    }

    if (overflowShare > 0.02 && unusedShare > 0.02) {
      recs.push({
        tone: 'warn',
        title: 'Capacity expires unused while overflow is still paid',
        text: `About ${formatTokens(baselineUnused)} prepaid tokens (${formatPercent(unusedShare)} of capacity) expire unused under FCFS while ${formatTokens(baselineOverflow)} tokens go to overflow. Because prepaid capacity expires each bucket, this usually points to a timing or capacity-shape mismatch rather than total capacity being too low.`,
      });
    }

    if (bestSaver.meanTotalCostSavings > EPS) {
      recs.push({
        tone: 'info',
        title: `${bestSaver.label} lowers estimated cost in this scenario`,
        text: `Mean estimated cost falls by ${formatMoney(bestSaver.meanTotalCostSavings, config.workload.currency)} per run (${formatSignedPercent(bestSaver.meanRelativeSavings)}) versus FCFS, while on-time compliance moves from ${formatPercent(baselineOnTime)} to ${formatPercent(bestOnTime)}. Savings are avoided overflow expenditure, not realised revenue.`,
      });
    } else if (bestSaver.meanTotalCostSavings < -EPS) {
      recs.push({
        tone: 'warn',
        title: 'No non-baseline algorithm beats FCFS on estimated cost here',
        text: `The best non-baseline option (${bestSaver.label}) costs ${formatMoney(-bestSaver.meanTotalCostSavings, config.workload.currency)} more per run on average than FCFS (${formatSignedPercent(bestSaver.meanRelativeSavings)}). This is reported honestly: priority-driven early overflow can cost more than waiting.`,
      });
    } else {
      recs.push({
        tone: 'info',
        title: 'Cost is tied in this scenario',
        text: `The lowest-spend candidate tied FCFS (mean difference ${formatMoney(bestSaver.meanTotalCostSavings, config.workload.currency)}). Other policies may cost more. Compare on-time compliance, completion and waiting time.`,
      });
    }

    if (benchmark.config.failureRate > 0 || benchmark.events.some((e) => e.type === 'temporary-failure')) {
      recs.push({
        tone: 'info',
        title: 'Failure and retry effects are simulated',
        text: `Base per-attempt failure rate is ${formatPercent(benchmark.config.failureRate)} with ${benchmark.config.retryLimit} retr${benchmark.config.retryLimit === 1 ? 'y' : 'ies'}. Under FCFS, retry overhead averages ${formatPercent(baseline?.aggregates.retryOverheadRatio?.mean ?? 0)} of scheduled tokens.`,
      });
    }

    const savingsShare = baselineCost && baselineCost > 0 ? bestSaver.meanTotalCostSavings / baselineCost : null;
    if (savingsShare !== null && savingsShare > 0.5) {
      recs.push({
        tone: 'warn',
        title: 'Large relative saving — check the baseline',
        text: 'A saving above 50% of baseline cost usually means overflow dominates the baseline. Verify that total capacity, fixed utilisation and the overflow price reflect your intended scenario before quoting this figure.',
      });
    }

    return { recs, baselineCost };
  }, [benchmark, config.workload.currency]);

  // ---------------------------------------------------------------------------
  // Loading / error / no-benchmark states
  // ---------------------------------------------------------------------------
  if (!benchmark || !best || !comparison || !benchmarkInsights) {
    if (autoState === 'running') {
      const pct = autoProgress.total > 0 ? Math.min(100, Math.round((autoProgress.completed / autoProgress.total) * 100)) : 0;
      return (
        <div className="fade-in">
          <PageHeader
            title="Overview"
            badge={<Badge tone="cyan">{SIMULATION_LABEL}</Badge>}
            description="TokenFlux is preparing a deterministic synthetic sample benchmark in a local Web Worker so this dashboard is never empty on first launch. No saved experiment is overwritten."
          />
          <Panel title="Preparing deterministic synthetic sample benchmark…" subtitle={`${config.name} · seed ${config.workload.seed} · one seed × six policies · runs entirely in this tab`}>
            <div className="flex items-start gap-2.5" role="status" aria-live="polite">
              <span className="mt-0.5 h-4 w-4 shrink-0 animate-spin rounded-full border-2 border-borderstrong border-t-accent" aria-hidden="true" />
              <div className="min-w-0 flex-1">
                <div className="text-[12.5px] text-text">{autoProgress.message || 'Preparing scenario…'}</div>
                <div className="mt-2">
                  <ProgressBar
                    value={autoProgress.completed}
                    max={Math.max(1, autoProgress.total)}
                    label={`${autoProgress.completed} / ${Math.max(1, autoProgress.total)} algorithm runs (${pct}%)`}
                  />
                </div>
                <p className="mt-3 text-[11.5px] leading-relaxed text-faint">
                  This is an illustrative synthetic workload with illustrative prices, not real production data. The simulation uses the current experiment
                  configuration and generates no network requests. Existing saved experiments in local storage are left untouched.
                </p>
              </div>
            </div>
            <div className="mt-4 flex flex-wrap gap-2">
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => onNavigate('simulation')}>
                <FlaskConical size={13} /> Open Simulation Lab
              </button>
              <button type="button" className="btn btn-ghost btn-sm" onClick={() => onNavigate('optimiser')}>
                <Sparkles size={13} /> Optimise a Prompt meanwhile
              </button>
            </div>
          </Panel>
        </div>
      );
    }

    if (autoState === 'error') {
      return (
        <div className="fade-in">
          <PageHeader title="Overview" badge={<Badge tone="cyan">{SIMULATION_LABEL}</Badge>} description="The automatic synthetic sample benchmark could not complete." />
          <Panel title="Sample benchmark could not run" subtitle="Nothing was changed or saved.">
            <div className="flex items-start gap-2.5 rounded-lg border border-bad/40 bg-bad/10 px-3 py-2.5 text-[12.5px] leading-relaxed text-bad" role="alert">
              <AlertTriangle size={16} className="mt-0.5 shrink-0" />
              <div>
                <div className="font-medium">Simulation worker error</div>
                <div className="mt-0.5 break-words opacity-90">{autoError}</div>
              </div>
            </div>
            <div className="mt-4 flex flex-wrap gap-2">
              <button type="button" className="btn btn-primary btn-sm" onClick={retryAuto}>
                <RefreshCw size={13} /> Retry sample benchmark
              </button>
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => onNavigate('simulation')}>
                <FlaskConical size={13} /> Open Simulation Lab
              </button>
              <button type="button" className="btn btn-ghost btn-sm" onClick={() => onNavigate('methodology')}>
                <BookOpen size={13} /> Read Methodology
              </button>
            </div>
          </Panel>
        </div>
      );
    }

    return (
      <div className="fade-in">
        <PageHeader
          title="Overview"
          badge={<Badge tone="cyan">{SIMULATION_LABEL}</Badge>}
          description="A local dashboard for measuring prompt token savings and simulating token-aware scheduling of AI workloads. Every number in this workspace is computed in your browser from deterministic models."
          actions={
            <button type="button" className="btn btn-primary" onClick={() => onNavigate('simulation')}>
              <FlaskConical size={14} /> Open Simulation Lab
            </button>
          }
        />
        <EmptyState
          icon={<BarChart3 size={26} />}
          title="No benchmark results in memory"
          description={`Results stay in memory for this session; saved experiments remain in local storage. Run the deterministic synthetic sample (seed ${config.workload.seed}, one seed × six policies) to populate this dashboard.`}
          action={
            <div className="flex flex-wrap justify-center gap-2">
              <button type="button" className="btn btn-primary" onClick={retryAuto}>
                <Play size={14} /> Run synthetic sample benchmark
              </button>
              <button type="button" className="btn btn-secondary" onClick={() => onNavigate('simulation')}>
                <FlaskConical size={14} /> Open Simulation Lab
              </button>
              <button type="button" className="btn btn-secondary" onClick={() => onNavigate('optimiser')}>
                <Sparkles size={14} /> Optimise a prompt
              </button>
            </div>
          }
        />
        <p className="mt-3 text-center text-[11.5px] text-faint">
          {config.name} · {config.workload.taskCount.toLocaleString('en-US')} tasks planned · prices are illustrative assumptions
        </p>
      </div>
    );
  }

  // ---------------------------------------------------------------------------
  // Dashboard
  // ---------------------------------------------------------------------------
  const currency = config.workload.currency;
  const rows = comparison.rowLookup;
  const savings = comparison.savings;
  const utilRow = rows.capacityUtilization;
  const onTimeRow = rows.deadlineCompliance;
  const overflowRow = rows.overflowTokens;
  const overflowCostRow = rows.overflowCost;
  const completedRow = rows.completedTasks;
  const deferredRow = rows.deferredTasks;
  const failedRow = rows.permanentlyFailedTasks;
  const violationsRow = rows.deadlineViolations;

  const totalTasks = scenario.tasks.length;
  const unfinishedBase = completedRow?.baseline !== null && completedRow?.baseline !== undefined ? Math.max(0, totalTasks - completedRow.baseline) : null;
  const unfinishedOpt = completedRow?.optimised !== null && completedRow?.optimised !== undefined ? Math.max(0, totalTasks - completedRow.optimised) : null;
  const unfinishedDiff = unfinishedBase !== null && unfinishedOpt !== null ? unfinishedOpt - unfinishedBase : null;

  const onTimeDelta = onTimeRow?.absoluteDiff ?? null;
  const utilDelta = utilRow?.absoluteDiff ?? null;
  const avoidedTokens = savings.overflowTokensAvoided;
  const totalCostSavings = savings.totalCostSavings;
  const bestLabel = best.label;

  const verdictTone =
    comparison.overallVerdict === 'improved'
      ? 'border-good/40 bg-good/10 text-good'
      : comparison.overallVerdict === 'worsened'
        ? 'border-bad/40 bg-bad/10 text-bad'
        : comparison.overallVerdict === 'mixed'
          ? 'border-warn/40 bg-warn/10 text-warn'
          : 'border-borderstrong bg-panel2 text-muted';

  const unchangedRows = comparison.rows.filter((r) => r.direction === 'same').map((r) => r.label);

  const chartData = comparison.buckets.map((b) => ({
    label: b.label,
    baseCost: b.baselineCumulativeCost,
    optCost: b.optimisedCumulativeCost,
    baseOverflow: b.baselineOverflow,
    optOverflow: b.optimisedOverflow,
    baseUsed: b.baselinePrepaidUsed,
    optUsed: b.optimisedPrepaidUsed,
    baseUnused: b.baselineUnused,
    optUnused: b.optimisedUnused,
  }));

  const chartSeries =
    chartMode === 'cost'
      ? [
          ...(showBaseline
            ? [{ key: 'baseCost', label: 'FCFS cumulative estimated cost', color: CHART.muted, kind: 'line' as const, strokeDasharray: '5 3' }]
            : []),
          ...(showOptimised
            ? [{ key: 'optCost', label: `${bestLabel} cumulative estimated cost`, color: CHART.accent, kind: 'line' as const }]
            : []),
        ]
      : chartMode === 'overflow'
        ? [
            ...(showBaseline ? [{ key: 'baseOverflow', label: 'FCFS overflow tokens', color: CHART.bad, kind: 'bar' as const }] : []),
            ...(showOptimised ? [{ key: 'optOverflow', label: `${bestLabel} overflow tokens`, color: CHART.warn, kind: 'bar' as const }] : []),
          ]
        : [
            ...(showBaseline
              ? [
                  { key: 'baseUsed', label: 'FCFS prepaid used', color: CHART.muted, kind: 'bar' as const },
                  { key: 'baseUnused', label: 'FCFS unused prepaid', color: CHART.bad, kind: 'line' as const, strokeDasharray: '4 3' },
                ]
              : []),
            ...(showOptimised
              ? [
                  { key: 'optUsed', label: `${bestLabel} prepaid used`, color: CHART.accent, kind: 'bar' as const },
                  { key: 'optUnused', label: `${bestLabel} unused prepaid`, color: CHART.cyan, kind: 'line' as const, strokeDasharray: '2 3' },
                ]
              : []),
          ];

  const categoryRows = Object.entries(workloadSummary.categoryCounts)
    .map(([category, count]) => ({ category, count, tokens: workloadSummary.categoryTokens[category] ?? 0 }))
    .sort((a, b) => b.count - a.count);
  const maxCategoryCount = Math.max(1, ...categoryRows.map((r) => r.count));

  const algorithmCostData = benchmark.algorithms.map((a) => ({
    name: algorithmInfo(a.algorithm).short,
    cost: a.aggregates.totalEstimatedCost?.mean ?? 0,
  }));
  const savingsData = benchmark.algorithms.map((a) => ({
    name: algorithmInfo(a.algorithm).short,
    savings: a.meanTotalCostSavings,
  }));

  return (
    <div className="fade-in">
      <PageHeader
        title="Overview"
        badge={<Badge tone="cyan">{SIMULATION_LABEL}</Badge>}
        description={`Experiment “${config.name}” · ${describeConfig({ name: config.name, workload: benchmark.config, events: benchmark.events, weights: benchmark.weights })}`}
        actions={
          <>
            <button type="button" className="btn btn-primary" onClick={() => setDemoOpen(true)}>
              <Play size={14} /> Start Demo
            </button>
            <button type="button" className="btn btn-secondary" onClick={() => onNavigate('simulation')}>
              <FlaskConical size={14} /> Explore Simulation Lab
            </button>
          </>
        }
      />

      <div className="mb-4 flex flex-wrap items-center gap-2 rounded-xl border border-border bg-panel px-3 py-2.5">
        <span className="section-label !mb-0 mr-1">Next steps</span>
        <button type="button" className="btn btn-secondary btn-sm" onClick={() => onNavigate('optimiser')}>
          <Sparkles size={13} /> Optimise a Prompt
        </button>
        <button type="button" className="btn btn-secondary btn-sm" onClick={() => onNavigate('comparison')}>
          <GitCompareArrows size={13} /> Compare Algorithms
        </button>
        <button type="button" className="btn btn-ghost btn-sm" onClick={() => onNavigate('methodology')}>
          <BookOpen size={13} /> View Methodology
        </button>
        <span className="ml-auto text-[11px] text-faint">
          Sample benchmark: {benchmark.totalRuns} run{benchmark.totalRuns === 1 ? '' : 's'} · seed{benchmark.seeds.length === 1 ? '' : 's'}{' '}
          {benchmark.seeds.join(', ')} · {formatNumber(benchmark.computeTimeMs, 0)} ms
        </span>
      </div>

      {comparison.fairness.warning && <div role="status" className="mb-4 rounded-lg border border-warn/40 bg-warn/10 p-3 text-sm text-warn">
        {comparison.fairness.warning}
      </div>}
      {savings.negativeSavings ? (
        <div className="mb-4 flex items-start gap-2.5 rounded-xl border border-bad/40 bg-bad/10 px-3.5 py-3 text-[12.5px] leading-relaxed text-bad" role="status">
          <AlertTriangle size={16} className="mt-0.5 shrink-0" />
          <p>
            <span className="font-semibold">Negative estimated saving on this workload.</span> The selected alternative on this seed ({bestLabel}) costs{' '}
            {formatMoney(Math.abs(totalCostSavings ?? 0), currency)} more than FCFS. It is shown unclamped; check on-time compliance, violations and the full
            algorithm table before choosing a policy.
          </p>
        </div>
      ) : null}

      {/* Primary metric cards */}
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi
          label="FCFS spend minus candidate"
          value={signedMoney(totalCostSavings, currency)}
          sub={`${bestLabel} · seed ${config.workload.seed} · ${formatSignedPercent(savings.relativeSavings)} relative${
            totalCostSavings !== null && Math.abs(totalCostSavings) <= EPS ? ' · tied' : ''
          } · illustrative estimate`}
          tone={comparison.fairness.warning ? 'warn' : savings.negativeSavings ? 'bad' : 'default'}
          provenance="estimated"
        />
        <Kpi
          label="Prepaid capacity utilisation"
          value={`${formatPercent(utilRow?.baseline ?? null)} → ${formatPercent(utilRow?.optimised ?? null)}`}
          sub={`FCFS → ${bestLabel} · ${signedPp(utilDelta)} · allocation metric, not cash`}
          tone={utilRow?.direction === 'worse' ? 'bad' : utilRow?.direction === 'better' ? 'good' : 'default'}
          provenance="simulated"
        />
        <Kpi
          label="Avoided overflow tokens"
          value={signedTokens(avoidedTokens)}
          sub={`FCFS ${formatTokens(overflowRow?.baseline ?? null)} → ${bestLabel} ${formatTokens(overflowRow?.optimised ?? null)} tokens${
            avoidedTokens !== null && avoidedTokens < -0.5 ? ' · candidate overflows more' : ''
          }`}
          tone={avoidedTokens !== null && avoidedTokens < -0.5 ? 'bad' : avoidedTokens !== null && avoidedTokens > 0.5 ? 'good' : 'default'}
          provenance="simulated"
        />
        <Kpi
          label="On-time task completion"
          value={`${formatPercent(onTimeRow?.baseline ?? null)} → ${formatPercent(onTimeRow?.optimised ?? null)}`}
          sub={`FCFS → ${bestLabel} · ${formatComparisonDelta(onTimeDelta, 'percent', currency)} · unfinished never counted`}
          tone={onTimeRow?.direction === 'worse' ? 'bad' : onTimeRow?.direction === 'better' ? 'good' : 'default'}
          provenance="simulated"
        />
      </div>

      {/* Additional metrics */}
      <div className="mt-4">
        <Panel
          title="Additional metrics"
          subtitle="Baseline (FCFS) and optimised values computed from the same prepared scenario, capacity profile, prices, seeds, deadlines and failure events."
        >
          <div className="grid gap-2.5 sm:grid-cols-2 xl:grid-cols-3">
            <MetricBox
              label="Total workload tokens"
              value={`${formatTokens(scenario.totalDemandTokens)} tokens`}
              sub={`${totalTasks.toLocaleString('en-US')} tasks · identical demand for both runs (before retry consumption)`}
            />
            <MetricBox
              label="Expiring capacity recovered"
              value={`${formatTokens(recovered.tokens)} tokens`}
              sub={
                recovered.tokens > 0
                  ? `${recovered.tasksMoved} task(s) moved by the rescue pass using prepaid capacity that would otherwise expire`
                  : 'Rescue pass: no arrived, unfinished, flexible, non-urgent work met expiring unused prepaid capacity in this run'
              }
              tone={recovered.tokens > 0 ? 'good' : 'default'}
            />
            <MetricBox
              label="Completed tasks"
              value={`${formatNumber(completedRow?.baseline ?? null, 0)} → ${formatNumber(completedRow?.optimised ?? null, 0)}`}
              sub={`Δ ${signedCount(completedRow?.absoluteDiff ?? null)} tasks · out of ${totalTasks.toLocaleString('en-US')}`}
              tone={completedRow?.direction === 'worse' ? 'bad' : completedRow?.direction === 'better' ? 'good' : 'default'}
            />
            <MetricBox
              label="Estimated overflow cost"
              value={`${formatMoney(overflowCostRow?.baseline ?? null, currency)} → ${formatMoney(overflowCostRow?.optimised ?? null, currency)}`}
              sub={`Δ ${signedMoney(overflowCostRow?.absoluteDiff ?? null, currency)} · illustrative overflow price, not an invoice`}
              tone={overflowCostRow?.direction === 'worse' ? 'bad' : overflowCostRow?.direction === 'better' ? 'good' : 'default'}
            />
            <MetricBox
              label="Deadline violations"
              value={`${formatNumber(violationsRow?.baseline ?? null, 0)} → ${formatNumber(violationsRow?.optimised ?? null, 0)}`}
              sub={`Δ ${signedCount(violationsRow?.absoluteDiff ?? null)} violations · late or unfinished`}
              tone={violationsRow?.direction === 'worse' ? 'bad' : violationsRow?.direction === 'better' ? 'good' : 'default'}
            />
            <MetricBox
              label="Unfinished tasks"
              value={`${formatNumber(unfinishedBase, 0)} → ${formatNumber(unfinishedOpt, 0)}`}
              sub={`Δ ${signedCount(unfinishedDiff)} · deferred ${formatNumber(deferredRow?.optimised ?? null, 0)} + failed ${formatNumber(failedRow?.optimised ?? null, 0)} (optimised) · included in deadline misses`}
              tone={unfinishedDiff !== null && unfinishedDiff > 0 ? 'bad' : unfinishedDiff !== null && unfinishedDiff < 0 ? 'good' : 'default'}
            />
          </div>
          <p className="mt-3 text-[11.5px] leading-relaxed text-faint">
            Fixed prepaid cost ({formatMoneyFixed(comparison.reproducible.pricing?.prepaidFixedCost ?? config.workload.prepaidFixedCost, currency, 2)}) is identical for both policies and is never
            counted twice. Savings are avoided modelled overflow expenditure, not realised cash. Utilisation changes are an allocation metric, shown separately.
          </p>
        </Panel>
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-[minmax(0,1.35fr)_minmax(0,1fr)]">
        {/* Interactive comparison chart */}
        <Panel
          title="Interactive baseline vs optimised comparison"
          subtitle={`FCFS vs ${bestLabel} on the identical prepared scenario · ${comparison.buckets.length} buckets · toggle the metric and series.`}
          actions={
            <Segmented<ChartMode>
              ariaLabel="Comparison chart metric"
              value={chartMode}
              onChange={setChartMode}
              options={[
                { value: 'cost', label: 'Cumulative cost' },
                { value: 'overflow', label: 'Overflow' },
                { value: 'capacity', label: 'Prepaid capacity' },
              ]}
            />
          }
        >
          <div className="mb-2.5 flex flex-wrap items-center gap-2">
            <span className="text-[11px] font-medium text-faint">Legend controls</span>
            <button
              type="button"
              aria-pressed={showBaseline}
              onClick={() => setShowBaseline((v) => !v)}
              className={`badge cursor-pointer ${showBaseline ? 'border-borderstrong bg-panel3 text-text' : 'border-border bg-panel2 text-faint line-through'}`}
            >
              <span className="inline-block h-2 w-2 rounded-full" style={{ background: CHART.muted }} aria-hidden="true" /> FCFS baseline
            </button>
            <button
              type="button"
              aria-pressed={showOptimised}
              onClick={() => setShowOptimised((v) => !v)}
              className={`badge cursor-pointer ${showOptimised ? 'border-accent/50 bg-accentsoft text-accentstrong' : 'border-border bg-panel2 text-faint line-through'}`}
            >
              <span className="inline-block h-2 w-2 rounded-full" style={{ background: CHART.accent }} aria-hidden="true" /> {bestLabel}
            </button>
          </div>
          {chartSeries.length === 0 ? (
            <div className="flex items-center justify-center rounded-lg border border-dashed border-borderstrong px-4 py-10 text-[12.5px] text-muted">
              Enable at least one series to draw the chart.
            </div>
          ) : (
            <SeriesChart
              data={chartData}
              xKey="label"
              height={285}
              valueFormatter={(v) =>
                chartMode === 'cost' ? formatMoney(v, currency) : `${formatTokens(v)} tokens`
              }
              yFormatter={(v) =>
                chartMode === 'cost' ? `${currency} ${smartFormat(v)}` : formatTokens(v)
              }
              series={chartSeries}
            />
          )}
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            {chartMode === 'cost'
              ? 'Cumulative estimated cost = fixed prepaid fee paid once + accumulated overflow expenditure. Both series share identical prices.'
              : chartMode === 'overflow'
                ? 'Overflow tokens scheduled per bucket. Zero values are drawn at zero; negative savings are never clamped.'
                : 'Prepaid tokens used (bars) and prepaid tokens unused/expired at the bucket boundary (dashed lines). Unused prepaid is not a cash refund.'}
          </p>
          <details className="mt-2.5">
            <summary className="cursor-pointer text-[11.5px] font-medium text-accentstrong">
              Accessible data table ({chartData.length} buckets)
            </summary>
            <div className="mt-2 overflow-x-auto rounded-lg border border-border">
              <table className="w-full min-w-[720px] border-collapse text-left">
                <thead>
                  <tr>
                    <th className="th">Bucket</th>
                    <th className="th text-right">FCFS prepaid used</th>
                    <th className="th text-right">{bestLabel} prepaid used</th>
                    <th className="th text-right">FCFS overflow</th>
                    <th className="th text-right">{bestLabel} overflow</th>
                    <th className="th text-right">FCFS cumulative cost</th>
                    <th className="th text-right">{bestLabel} cumulative cost</th>
                  </tr>
                </thead>
                <tbody>
                  {comparison.buckets.map((b) => (
                    <tr key={b.period}>
                      <td className="td font-medium">{b.label}</td>
                      <td className="td tabular text-right">{formatTokens(b.baselinePrepaidUsed)}</td>
                      <td className="td tabular text-right">{formatTokens(b.optimisedPrepaidUsed)}</td>
                      <td className="td tabular text-right">{formatTokens(b.baselineOverflow)}</td>
                      <td className="td tabular text-right">{formatTokens(b.optimisedOverflow)}</td>
                      <td className="td tabular text-right">{formatMoney(b.baselineCumulativeCost, currency)}</td>
                      <td className="td tabular text-right">{formatMoney(b.optimisedCumulativeCost, currency)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </details>
        </Panel>

        {/* Optimisation summary */}
        <Panel
          title="Optimisation summary"
          subtitle={`What changed, why, and what it costs in service quality — ${bestLabel} vs FCFS.`}
          actions={
            <span className={`badge border ${verdictTone}`}>
              {comparison.overallVerdict === 'improved'
                ? 'Improved'
                : comparison.overallVerdict === 'worsened'
                  ? 'Worsened'
                  : comparison.overallVerdict === 'mixed'
                    ? 'Mixed trade-offs'
                    : 'Tied'}
            </span>
          }
        >
          <div className="flex flex-col gap-3">
            <div>
              <div className="section-label mb-1">What</div>
              <p className="text-[12.5px] leading-relaxed text-muted">
                <span className="font-medium text-text">{bestLabel}</span> is the candidate policy compared with FCFS on the identical prepared scenario.
                Estimated cost moves from {formatMoney(savings.baselineCost, currency)} to {formatMoney(savings.optimisedCost, currency)} (
                <span className={savings.negativeSavings ? 'font-medium text-bad' : 'font-medium text-text'}>{signedMoney(totalCostSavings, currency)}</span>,{' '}
                {formatSignedPercent(savings.relativeSavings)} relative). Completed tasks: {formatNumber(completedRow?.baseline ?? null, 0)} →{' '}
                {formatNumber(completedRow?.optimised ?? null, 0)}; unfinished: {formatNumber(unfinishedBase, 0)} → {formatNumber(unfinishedOpt, 0)}.
              </p>
            </div>
            <div>
              <div className="section-label mb-1">Why (binding constraints)</div>
              <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
                {comparison.bindingConstraints.map((c, i) => (
                  <li key={i}>{c}</li>
                ))}
              </ul>
            </div>
            <div className="grid gap-3 sm:grid-cols-2">
              <div>
                <div className="section-label mb-1">Improved</div>
                <ul className="flex flex-col gap-1 text-[11.5px] leading-snug text-muted">
                  {comparison.improved.length === 0 ? <li className="text-faint">No compared metric improved.</li> : null}
                  {comparison.improved.slice(0, 5).map((s, i) => (
                    <li key={i} className="flex gap-1.5">
                      <CheckCircle2 size={12} className="mt-0.5 shrink-0 text-good" /> {s}
                    </li>
                  ))}
                </ul>
              </div>
              <div>
                <div className="section-label mb-1">Worse</div>
                <ul className="flex flex-col gap-1 text-[11.5px] leading-snug text-muted">
                  {comparison.worse.length === 0 ? <li className="text-faint">Nothing got worse among the compared metrics.</li> : null}
                  {comparison.worse.slice(0, 5).map((s, i) => (
                    <li key={i} className="flex gap-1.5">
                      <AlertTriangle size={12} className="mt-0.5 shrink-0 text-warn" /> {s}
                    </li>
                  ))}
                </ul>
                {unchangedRows.length > 0 ? (
                  <p className="mt-1.5 text-[11px] leading-snug text-faint">Unchanged: {unchangedRows.join(', ')}.</p>
                ) : null}
              </div>
            </div>
            <div className="rounded-lg border border-border bg-panel2 px-3 py-2.5">
              <div className="section-label mb-1.5">Reproducibility</div>
              <div className="grid gap-x-4 sm:grid-cols-2">
                <StatRow label="Baseline" value="FCFS" />
                <StatRow label="Candidate" value={bestLabel} />
                <StatRow label="Seed" value={config.workload.seed} />
                <StatRow label="Scenario" value={config.name} />
                <StatRow label="Pricing" value={`${currency} · illustrative`} />
                <StatRow label="Task source" value={customTasks ? 'Imported task list' : 'Deterministic synthetic workload'} />
                <StatRow label="Engine" value={ENGINE_VERSION} />
                <StatRow label="Benchmark" value={`${benchmark.totalRuns} runs · ${seedText(benchmark.seeds)}`} />
              </div>
              <p className="mt-2 text-[11px] leading-relaxed text-faint">
                Overflow price {formatMoney(config.workload.overflowPricePerMillion, currency, 2)} / 1M tokens; fixed prepaid cost{' '}
                {formatMoney(config.workload.prepaidFixedCost, currency, 2)}. This summary re-simulates FCFS and {bestLabel} on seed {config.workload.seed} so
                the chart is per-bucket; the benchmark table uses means across {benchmark.seeds.length} seed{benchmark.seeds.length === 1 ? '' : 's'}.
              </p>
            </div>
          </div>
        </Panel>
      </div>

      {/* Benchmark table + insights */}
      <div className="mt-4 grid gap-4 xl:grid-cols-[minmax(0,1.35fr)_minmax(0,1fr)]">
        <Panel
          title="Benchmark: mean outcomes by algorithm"
          subtitle={`${benchmark.seeds.length} seed${benchmark.seeds.length === 1 ? '' : 's'} · ${benchmark.totalRuns} deterministic runs · ${benchmark.taskSource} workload (${benchmark.taskCount.toLocaleString('en-US')} tasks)${benchmark.cancelled ? ' · partial (cancelled)' : ''}`}
        >
          <div tabIndex={0} role="region" aria-label="Benchmark outcomes, scroll for more columns" className="overflow-x-auto rounded-lg border border-border">
            <table className="w-full min-w-[840px] border-collapse text-left">
              <thead>
                <tr>
                  <th className="th min-w-[190px]">Algorithm</th>
                  <th className="th text-right">Mean estimated cost</th>
                  <th className="th text-right">FCFS spend minus candidate</th>
                  <th className="th text-right">Completion</th>
                  <th className="th text-right">Relative</th>
                  <th className="th text-right">Overflow tokens</th>
                  <th className="th text-right">Unused prepaid</th>
                  <th className="th text-right">On-time</th>
                  <th className="th text-right">Objective</th>
                  <th className="th text-right">Compute (measured)</th>
                </tr>
              </thead>
              <tbody>
                {benchmark.algorithms.map((a) => {
                  const isBaseline = a.algorithm === 'fcfs';
                  return (
                    <tr key={a.algorithm} className={!isBaseline && Math.abs(a.meanTotalCostSavings - best.meanTotalCostSavings) <= EPS ? 'bg-accentsoft/40' : undefined}>
                      <td className="td">
                        <div className="flex flex-wrap items-center gap-1.5">
                          <span className="font-medium">{a.label}</span>
                          {isBaseline ? <Badge>Baseline</Badge> : null}
                          {Math.abs(a.meanTotalCostSavings - best.meanTotalCostSavings) <= EPS && !isBaseline ? <Badge>Lowest candidate spend</Badge> : null}
                        </div>
                      </td>
                      <td className="td tabular text-right">{formatMoney(a.aggregates.totalEstimatedCost?.mean, currency)}</td>
                      <td className={`td tabular text-right ${a.meanTotalCostSavings < -EPS ? 'text-bad' : a.meanTotalCostSavings > EPS ? 'text-good' : ''}`}>
                        {isBaseline ? '—' : `${a.meanTotalCostSavings > 0 ? '+' : ''}${formatMoney(a.meanTotalCostSavings, currency)}`}
                      </td>
                      <td className="td tabular text-right">{formatPercent(a.aggregates.completionRate?.mean)}</td>
                      <td className="td tabular text-right">{isBaseline ? '—' : formatSignedPercent(a.meanRelativeSavings)}</td>
                      <td className="td tabular text-right">{formatTokens(a.aggregates.overflowTokens?.mean)}</td>
                      <td className="td tabular text-right">{formatTokens(a.aggregates.unusedPrepaid?.mean)}</td>
                      <td className="td tabular text-right">{formatPercent(a.aggregates.deadlineCompliance?.mean)}</td>
                      <td className="td tabular text-right">{formatNumber(a.meanObjectiveTotal, 4)}</td>
                      <td className="td tabular text-right">{formatNumber(a.meanComputeTimeMs, 2)} ms</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            {benchmark.seeds.length === 1
              ? `Single seed run (seed ${benchmark.seeds[0]}): averages equal that seed's values and no dispersion is estimated. Run more seeds on the Algorithm Benchmarks page for mean/median/spread summaries.`
              : `Means across ${benchmark.seeds.length} seeds. Per-seed dispersion is available on the Algorithm Benchmarks page.`}{' '}
            Timing depends on this device. Lowest candidate spend excludes FCFS and may reflect fewer completed tasks.{' '}
            <button type="button" className="cursor-pointer font-medium text-accentstrong hover:underline" onClick={() => onNavigate('benchmarks')}>
              Open full benchmarks
            </button>
          </p>
        </Panel>

        <div className="flex flex-col gap-4">
          <Panel title="What the numbers suggest" subtitle="Rule-based observations computed from this benchmark run — not prescriptive advice.">
            <ul className="flex flex-col gap-2.5">
              {benchmarkInsights.recs.slice(0, 4).map((r, i) => {
                const Icon = r.tone === 'warn' ? AlertTriangle : r.tone === 'good' ? CheckCircle2 : Lightbulb;
                const color = r.tone === 'warn' ? 'text-warn' : r.tone === 'good' ? 'text-good' : 'text-accentstrong';
                return (
                  <li key={i} className="flex items-start gap-2.5 rounded-lg border border-border bg-panel2 px-3 py-2.5">
                    <Icon size={15} className={`mt-0.5 shrink-0 ${color}`} />
                    <div className="min-w-0">
                      <div className="text-[12.5px] font-medium text-text">{r.title}</div>
                      <p className="mt-0.5 text-[11.5px] leading-relaxed text-muted">{r.text}</p>
                    </div>
                  </li>
                );
              })}
            </ul>
          </Panel>

          <Panel title="Workload composition" subtitle={`Seed ${config.workload.seed} · prepared tasks including demand spikes`}>
            <div className="grid gap-2.5 sm:grid-cols-3">
              <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
                <div className="section-label">Task count</div>
                <div className="tabular mt-0.5 text-[17px] font-semibold text-text">{workloadSummary.taskCount.toLocaleString('en-US')}</div>
              </div>
              <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
                <div className="section-label">Mean / median tokens</div>
                <div className="tabular mt-0.5 text-[17px] font-semibold text-text">
                  {formatTokens(workloadSummary.meanTokens)} <span className="text-[12px] font-normal text-muted">/ {formatTokens(workloadSummary.medianTokens)}</span>
                </div>
              </div>
              <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
                <div className="section-label">Urgent / flexible</div>
                <div className="tabular mt-0.5 text-[17px] font-semibold text-text">
                  {formatPercent(workloadSummary.taskCount > 0 ? workloadSummary.urgentCount / workloadSummary.taskCount : null)}{' '}
                  <span className="text-[12px] font-normal text-muted">/ {formatPercent(workloadSummary.taskCount > 0 ? workloadSummary.flexibleCount / workloadSummary.taskCount : null)}</span>
                </div>
              </div>
            </div>
            <div className="mt-3 flex flex-col gap-2">
              {categoryRows.map((row) => (
                <div key={row.category} className="grid grid-cols-[110px_1fr_112px] items-center gap-2 text-[12px]">
                  <span className="truncate text-muted" title={row.category}>
                    {row.category}
                  </span>
                  <div className="h-2 overflow-hidden rounded-full bg-panel3">
                    <div className="h-full rounded-full bg-accent" style={{ width: `${(row.count / maxCategoryCount) * 100}%` }} />
                  </div>
                  <span className="tabular text-right text-[11.5px] text-muted">
                    {row.count.toLocaleString('en-US')} · {formatTokens(row.tokens)}
                  </span>
                </div>
              ))}
            </div>
            <p className="mt-2.5 text-[11px] leading-relaxed text-faint">
              Workloads are deterministic synthetic populations produced from the seed and configuration (or fixed imported tasks when present). Composition is
              identical across algorithms within a seed.
            </p>
          </Panel>
        </div>
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel title="Mean estimated cost by algorithm" subtitle="Prepaid fixed cost plus mean overflow expenditure across the benchmark seeds (illustrative pricing).">
          <SeriesChart
            data={algorithmCostData}
            xKey="name"
            height={240}
            legend={false}
            valueFormatter={(v) => formatMoney(v, currency)}
            yFormatter={(v) => `${currency} ${smartFormat(v)}`}
            series={[{ key: 'cost', label: 'Mean estimated cost', color: CHART.accent, kind: 'bar' }]}
          />
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            {formatMoneyFixed(benchmark.scenarioStats.totalPrepaidCost, currency, 2)} of fixed prepaid cost is identical for every algorithm; differences come
            only from modelled overflow expenditure.
          </p>
        </Panel>
        <Panel title="Mean cost difference vs FCFS" subtitle="Positive bars show lower simulated spend, which may reflect fewer completions. Negative bars show higher spend.">
          <SignedBarChart
            data={savingsData}
            xKey="name"
            valueKey="savings"
            name="Mean saving vs FCFS"
            height={240}
            valueFormatter={(v) => formatMoney(v, currency)}
            labelFormatter={(l) => `${String(l)} · vs FCFS`}
          />
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            Computed per seed as FCFS total estimated cost minus candidate total estimated cost, then averaged. Relative savings are N/A if baseline cost is zero.
          </p>
        </Panel>
      </div>

      {promptStats ? (
        <div className="mt-4">
          <Panel
            title="Prompt-layer savings (separate from scheduling)"
            subtitle="Measured token counts from the Token Optimiser; never combined with the scheduling estimates above."
            actions={
              <button type="button" className="btn btn-ghost btn-sm" onClick={() => onNavigate('finance')}>
                Open Financial Intelligence <ArrowRight size={13} />
              </button>
            }
          >
            <div className="grid gap-2 sm:grid-cols-3">
              <StatRow label="Encoding / mode" value={`${promptStats.encoding} · ${promptStats.mode}`} />
              <StatRow label="Measured tokens" value={`${promptStats.originalTokens.toLocaleString('en-US')} → ${promptStats.optimisedTokens.toLocaleString('en-US')}`} />
              <StatRow label="Reduction" value={formatPercent(promptStats.reductionFraction)} hint="measured token counts" />
            </div>
          </Panel>
        </div>
      ) : null}

      <div className="mt-4 flex flex-wrap items-center gap-2 text-[11.5px] leading-relaxed text-faint">
        <Badge tone="cyan">{SIMULATION_LABEL}</Badge>
        <span>
          Measured: tokenizer counts and algorithm compute times on this device. Simulated: task demand, failures, schedules and allocations. Estimated: costs
          using illustrative, editable prices. Compute time on this benchmark run: {formatNumber(benchmark.computeTimeMs, 1)} ms wall time. No data left your
          browser.
        </span>
        <button
          type="button"
          className="btn btn-ghost btn-sm"
          onClick={() => {
            void copyToClipboard(JSON.stringify({
              scenario: config.name, baseSeed: config.workload.seed, evaluatedSeeds: benchmark.seeds,
              firstSeedStats: benchmark.scenarioStats, weights: config.weights, engine: benchmark.engineVersion,
            })).then(ok => toast(ok ? 'Run statistics copied to clipboard.' : 'Clipboard is unavailable in this browser.', ok ? 'success' : 'warn'));
          }}
        >
          Copy run stats
        </button>
      </div>

      {demoOpen ? (
        <Suspense fallback={<p role="status">Loading guided demo…</p>}>
          <InteractiveDemo onClose={() => setDemoOpen(false)} onNavigate={onNavigate} />
        </Suspense>
      ) : null}
    </div>
  );
}

function seedText(seeds: number[]): string {
  if (seeds.length === 0) return 'no seeds';
  if (seeds.length === 1) return `seed ${seeds[0]}`;
  return `seeds ${seeds.join(', ')}`;
}
