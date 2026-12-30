import { useEffect, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import {
  AlertTriangle,
  ArrowLeft,
  ArrowRight,
  CheckCircle2,
  FlaskConical,
  RotateCcw,
  ShieldCheck,
  Sparkles,
  X,
  XCircle,
} from 'lucide-react';
import { ALGORITHMS, algorithmInfo, type AlgorithmId } from '../engine/scheduler/model';
import { buildComparisonReport, type ComparisonReport, type ComparisonRow } from '../engine/comparison';
import { buildScenario } from '../engine/scenarioBuild';
import { runAlgorithm } from '../engine/scheduler/algorithms';
import { formatInt, formatMoney, formatPercent, formatTokens } from '../engine/finance';
import { SIMULATION_LABEL } from '../engine/version';
import { cloneRules, validateJsonText, validationPresetById, VALIDATION_DISCLAIMER } from '../engine/validation';
import { materializeScenario } from '../engine/scenarios';
import { defaultOptionsForMode, optimisePrompt } from '../engine/optimizer';
import { countTokens } from '../engine/tokenizer';
import type { RouteId } from '../lib/useHashRoute';
import { Badge, Kpi, Segmented, StatRow } from './ui';
import { CHART, ChartNote, SeriesChart } from './charts';

interface DemoAlgoReport {
  alg: AlgorithmId;
  label: string;
  report: ComparisonReport;
}

// This component never receives live tasks or writes to the experiment store.
const config = materializeScenario('standard-enterprise');

function serviceWarning({ warning, completionGapTasks }: ComparisonReport['fairness']) {
  return warning?.replace('task(s)', Math.abs(completionGapTasks) === 1 ? 'task' : 'tasks');
}

// Keep small changes visible without changing the report or its exports.
function precision(change: number | null, minimum = 2) {
  if (!change) return minimum;
  return Math.min(6, Math.max(minimum, Math.ceil(-Math.log10(Math.abs(change)))));
}

function signed(value: number, digits: number) {
  const rounded = Number(value.toFixed(digits));
  return `${rounded > 0 ? '+' : ''}${rounded.toFixed(digits)}`;
}

function demoCost(value: number | null, showSign = false) {
  if (value === null) return 'N/A';
  const rounded = Number(value.toFixed(6));
  return `${showSign && rounded > 0 ? '+' : ''}${formatMoney(rounded, config.workload.currency, 6)}`;
}

function relativeChange(fraction: number | null) {
  if (fraction === null) return 'N/A';
  const percent = fraction * 100;
  return `${signed(percent, precision(percent, 4))}%`;
}

function metricValue(row: ComparisonRow | undefined, field: 'baseline' | 'optimised' | 'absoluteDiff') {
  const value = row?.[field];
  if (!row || value == null) return 'N/A';
  const delta = field === 'absoluteDiff';
  switch (row.unit) {
    case 'money': return demoCost(value, delta);
    case 'tokens':
    case 'count': return `${delta && value > 0 ? '+' : ''}${formatInt(value)}`;
    case 'percent': {
      const digits = precision((row.absoluteDiff ?? 0) * 100);
      return delta ? `${signed(value * 100, digits)} pp` : formatPercent(value, digits);
    }
    default: {
      const digits = precision(row.absoluteDiff, row.unit === 'ratio' ? 3 : 2);
      return delta ? signed(value, digits) : value.toFixed(digits);
    }
  }
}

function ratePair(row: ComparisonRow | undefined) {
  return `${metricValue(row, 'baseline')} → ${metricValue(row, 'optimised')}`;
}

const prompt = 'Summarise the invoice in one sentence.\nSummarise the invoice in one sentence.\nKeep all amounts in USD.';
const cleaned = optimisePrompt(prompt, defaultOptionsForMode('balanced')).optimisedText;

function PromptExample() {
  const [status, setStatus] = useState('');
  const busy = status === 'Counting locally…';
  async function measure() {
    setStatus('Counting locally…');
    try {
      const [before, after] = await Promise.all([prompt, cleaned].map(text => countTokens(text, 'cl100k_base')));
      setStatus(`cl100k_base · ${before} → ${after} tokens · difference ${before! - after!}`);
    } catch {
      setStatus('Tokenizer unavailable. Retry when the local assets are accessible.');
    }
  }
  return (
    <section className="rounded-xl border border-border bg-panel2 p-4">
      <h3 className="font-semibold">Token optimisation</h3>
      <div className="my-3 grid gap-3 sm:grid-cols-2">
        {[prompt, cleaned].map((text, index) => (
          <div key={index}>
            <div className="section-label mb-1">{index ? 'Balanced clean-up' : 'Synthetic prompt'}</div>
            <p className="whitespace-pre-line text-[13px]">{text}</p>
          </div>
        ))}
      </div>
      <button type="button" className="btn btn-secondary btn-sm" disabled={busy} onClick={measure}>Count tokens</button>
      <span role="status" className="ml-2 text-xs text-accentstrong">{status}</span>
      <p className="mt-2 text-xs text-muted">Check meaning after removing repetition. This example is separate from scheduling costs.</p>
    </section>
  );
}

const DEMO_ALGORITHMS = ALGORITHMS.filter((a) => a.id !== 'fcfs').map((a) => a.id);

const STEPS = [
  { key: 'workload', label: 'Prompt and workload' },
  { key: 'problem', label: 'Prepaid capacity' },
  { key: 'optimise', label: 'Scheduling simulation' },
  { key: 'results', label: 'Side-by-side results' },
  { key: 'validation', label: 'Output validation' },
  { key: 'explore', label: 'Explore independently' },
] as const;

const VALIDATION_PRESET = validationPresetById('invoice-extraction') ?? validationPresetById('support-classification');

export function InteractiveDemo({
  onClose,
  onNavigate,
}: {
  onClose: () => void;
  onNavigate: (route: RouteId) => void;
}) {
  const [step, setStep] = useState(0);
  const [reports, setReports] = useState<DemoAlgoReport[] | null>(null);
  const [selectedAlg, setSelectedAlg] = useState<AlgorithmId | null>(null);
  const [validationSide, setValidationSide] = useState<'invalid' | 'valid'>('invalid');
  const [exploreSeed, setExploreSeed] = useState(config.workload.seed);
  const [exploreFlex, setExploreFlex] = useState(config.workload.flexRatio);
  const [exploreFailure, setExploreFailure] = useState(config.workload.failureRate);
  const dialogRef = useRef<HTMLDivElement | null>(null);
  const bodyRef = useRef<HTMLDivElement | null>(null);
  const resetValues = () => {
    setExploreSeed(config.workload.seed);
    setExploreFlex(config.workload.flexRatio);
    setExploreFailure(config.workload.failureRate);
  };
  useEffect(() => {
    bodyRef.current?.scrollTo(0, 0);
    dialogRef.current?.parentElement?.scrollTo(0, 0);
  }, [step]);
  const onCloseRef = useRef(onClose);
  useEffect(() => {
    onCloseRef.current = onClose;
  }, [onClose]);

  const currency = config.workload.currency;

  const scenario = useMemo(
    () => buildScenario(config.workload, null, config.events),
    [],
  );

  // Run the real deterministic algorithms on the prepared workload. This is deferred
  // to the next task so the dialog paints its busy state first — there are no timers or
  // artificial delays, only the real computation time.
  useEffect(() => {
    let cancelled = false;
    setReports(null);
    const timer = window.setTimeout(() => {
      const next: DemoAlgoReport[] = DEMO_ALGORITHMS.map((alg) => ({
        alg,
        label: ALGORITHMS.find((a) => a.id === alg)?.label ?? alg,
        report: buildComparisonReport({
          scenario,
          algorithm: alg,
          weights: config.weights,
          scenarioName: config.name,
          seed: config.workload.seed,
          taskSource: 'generated',
        }),
      }));
      if (!cancelled) setReports(next);
    }, 0);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [scenario]);

  const bestReport = useMemo(() => {
    if (!reports || reports.length === 0) return null;
    return reports.reduce((best, cur) => {
      const a = cur.report.savings.totalCostSavings ?? -Infinity;
      const b = best.report.savings.totalCostSavings ?? -Infinity;
      return a > b + 1e-12 ? cur : best;
    }, reports[0]!);
  }, [reports]);

  const activeReport = useMemo(() => {
    if (!reports) return null;
    return (selectedAlg ? reports.find((r) => r.alg === selectedAlg) : null) ?? bestReport;
  }, [reports, selectedAlg, bestReport]);

  const validation = useMemo(() => {
    if (!VALIDATION_PRESET) return null;
    const rules = cloneRules(VALIDATION_PRESET.rules);
    return {
      preset: VALIDATION_PRESET,
      valid: validateJsonText(VALIDATION_PRESET.exampleValid, rules),
      invalid: validateJsonText(VALIDATION_PRESET.exampleInvalid, rules),
      document: validationSide === 'invalid' ? VALIDATION_PRESET.exampleInvalid : VALIDATION_PRESET.exampleValid,
    };
  }, [validationSide]);

  // Live exploration: one-at-a-time assumption edits re-run the real algorithms.
  const explore = useMemo(() => {
    if (!activeReport || step !== 5) return null;
    const cfg = { ...config.workload, seed: exploreSeed, flexRatio: exploreFlex, failureRate: exploreFailure };
    const s = buildScenario(cfg, null, config.events);
    const report = buildComparisonReport({
      scenario: s,
      algorithm: activeReport.alg,
      weights: config.weights,
      scenarioName: `${config.name} · demo assumptions`,
      seed: exploreSeed,
      taskSource: 'generated',
    });
    const withRescue = runAlgorithm(activeReport.alg, s, { includeDetails: false, weights: config.weights, rescueExpiring: true });
    return {
      report,
      tasks: s.tasks.length,
      recoveredTokens: withRescue.rescue?.tokens ?? 0,
      tasksMoved: withRescue.rescue?.tasksMoved ?? 0,
    };
  }, [activeReport, step, exploreSeed, exploreFlex, exploreFailure]);

  useEffect(() => {
    const node = dialogRef.current;
    const previouslyFocused = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const root = document.getElementById('root');
    const overflow = document.body.style.overflow;
    if (root) root.inert = true;
    document.body.style.overflow = 'hidden';
    if (node) node.focus();
    const focusable = (): HTMLElement[] => {
      if (!node) return [];
      return Array.from(
        node.querySelectorAll<HTMLElement>(
          'button:not([disabled]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])',
        ),
      ).filter((el) => el.offsetParent !== null);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        onCloseRef.current();
        return;
      }
      if (e.key !== 'Tab') return;
      const items = focusable();
      if (items.length === 0) {
        e.preventDefault();
        return;
      }
      const first = items[0]!;
      const last = items[items.length - 1]!;
      const active = document.activeElement;
      if (e.shiftKey && (active === first || active === node)) {
        e.preventDefault();
        last.focus();
      } else if (!e.shiftKey && active === last) {
        e.preventDefault();
        first.focus();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('keydown', onKey);
      if (root) root.inert = false;
      document.body.style.overflow = overflow;
      previouslyFocused?.focus?.();
    };
  }, []);

  const report = activeReport?.report ?? null;
  const rows = report?.rowLookup;
  const costRow = rows?.totalEstimatedCost;
  const utilRow = rows?.capacityUtilization;
  const onTimeRow = rows?.deadlineCompliance;
  const completedRow = rows?.completedTasks;
  const overflowRow = rows?.overflowTokens;
  const metricRows = [
    { label: 'Total estimated cost', row: costRow },
    { label: 'Overflow tokens', row: overflowRow },
    { label: 'Prepaid utilisation', row: utilRow },
    { label: 'On-time completion', row: onTimeRow },
    { label: 'Completed tasks', row: completedRow },
  ];
  const negative = report?.savings.negativeSavings ?? false;
  const policy = activeReport && algorithmInfo(activeReport.alg);
  const improved = report?.rows.filter(row => row.direction === 'better').slice(0, 5) ?? [];
  const worse = report?.rows.filter(row => row.direction === 'worse').slice(0, 5) ?? [];

  const chartData = report
    ? report.buckets.map((b) => ({
        label: b.label,
        baseCost: b.baselineCumulativeCost,
        optCost: b.optimisedCumulativeCost,
        baseOverflow: b.baselineOverflow,
        optOverflow: b.optimisedOverflow,
        basePrepaid: b.baselinePrepaidUsed,
        optPrepaid: b.optimisedPrepaidUsed,
      }))
    : [];

  const unfinished = (r: ComparisonReport): { baseline: number | null; optimised: number | null } => {
    const completed = r.rowLookup.completedTasks;
    if (!completed || completed.baseline === null || completed.optimised === null) return { baseline: null, optimised: null };
    const total = scenario.tasks.length;
    return { baseline: Math.max(0, total - completed.baseline), optimised: Math.max(0, total - completed.optimised) };
  };

  const exploreUnfinished = explore ? unfinished(explore.report) : { baseline: null, optimised: null };
  const reportUnfinished = report ? unfinished(report) : { baseline: null, optimised: null };

  const goto = (route: RouteId) => {
    onClose();
    onNavigate(route);
  };

  const stepReady = step < 2 || reports !== null;

  return createPortal(
    <div className="fixed inset-0 z-[80] flex items-start justify-center overflow-y-auto bg-black/65 p-2 backdrop-blur-[1px] sm:p-4" role="presentation">
      <div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-label="Interactive guided demo"
        tabIndex={-1}
        className="my-auto flex w-full max-w-[1080px] flex-col overflow-hidden rounded-2xl border border-borderstrong bg-panel shadow-2xl outline-none"
      >
        {/* Header */}
        <div className="relative flex flex-wrap items-start justify-between gap-3 border-b border-border px-4 py-3.5 sm:px-6">
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <Badge tone="accent">Interactive demo</Badge>
              <span className="w-full text-[11.5px] text-faint sm:w-auto">{SIMULATION_LABEL}</span>
            </div>
            <h2 aria-live="polite" className="mt-1 text-[18px] leading-tight font-semibold text-text">{STEPS[step]!.label}</h2>
            <div className="mt-0.5 text-[11.5px] text-muted">
              Step {step + 1} of {STEPS.length} · {config.name}
            </div>
          </div>
          <div className="absolute top-1 right-3 flex items-center gap-1.5 sm:static">
            <button type="button" className="btn btn-ghost btn-sm" onClick={onClose} title="Skip the guided demo">
              Skip
            </button>
            <button type="button" className="btn btn-ghost !p-2" onClick={onClose} aria-label="Exit guided demo">
              <X size={16} />
            </button>
          </div>
        </div>

        {/* Step dots */}
        <div className="flex flex-wrap gap-1.5 border-b border-border bg-panel2/60 px-4 py-2.5 sm:px-6" role="tablist" aria-label="Demo steps">
          {STEPS.map((s, i) => (
            <button
              key={s.key}
              type="button"
              role="tab"
              id={`demo-step-${i}`}
              aria-controls="demo-panel"
              tabIndex={step === i ? 0 : -1}
              aria-label={s.label}
              aria-selected={i === step}
              onKeyDown={(event) => {
                const offset = event.key === 'ArrowLeft' ? -1 : event.key === 'ArrowRight' ? 1 : 0;
                if (!offset) return;
                event.preventDefault();
                const next = (i + offset + STEPS.length) % STEPS.length;
                event.currentTarget.parentElement?.querySelectorAll('button')[next]?.focus();
                setStep(next);
              }}
              onClick={() => setStep(i)}
              className={`inline-flex cursor-pointer items-center gap-1.5 rounded-full border px-2.5 py-1 text-[11px] transition-colors ${
                i === step
                  ? 'border-accent bg-accentsoft font-medium text-accentstrong'
                  : i < step
                    ? 'border-good/35 bg-good/8 text-good'
                    : 'border-border bg-panel text-faint hover:text-text'
              }`}
            >
              <span className="tabular">{i + 1}</span>
              <span className="hidden sm:inline">{s.label}</span>
            </button>
          ))}
        </div>

        {/* Body */}
        <div ref={bodyRef} tabIndex={0} id="demo-panel" role="tabpanel" aria-labelledby={`demo-step-${step}`} className="max-h-[calc(100dvh-300px)] min-h-[220px] overflow-y-auto px-4 py-4 sm:max-h-[calc(100dvh-290px)] sm:px-6 lg:max-h-[calc(100dvh-260px)]">
          {step === 0 ? (
            <div className="flex flex-col gap-4">
              <PromptExample />
              <p className="text-[13px] leading-relaxed text-muted">
                Follow a synthetic batch from arrival to payment. The final step lets you change these assumptions.
                Your current experiment, imported tasks and saved data stay separate.
              </p>
              <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
                <Kpi label="Incoming tasks" value={scenario.tasks.length.toLocaleString('en-US')} sub={`${config.workload.periods} buckets · ${config.workload.bucketHours} h per bucket`} provenance="simulated" />
                <Kpi label="Prepaid token capacity" value={formatTokens(config.workload.totalCapacity)} sub={`${formatPercent(config.workload.fixedUtilisation)} reserved for fixed utilisation`} provenance="simulated" />
                <Kpi label="Flexible workload" value={formatPercent(config.workload.flexRatio)} sub={`${formatPercent(config.workload.urgentRatio)} urgent (priority 4–5)`} provenance="simulated" />
                <Kpi label="Failure / retry assumptions" value={`${formatPercent(config.workload.failureRate)} · ${config.workload.retryLimit} retr${config.workload.retryLimit === 1 ? 'y' : 'ies'}`} sub={`Deadlines ${config.workload.minDeadlineBuckets}–${config.workload.maxDeadlineBuckets} buckets after arrival`} provenance="simulated" />
              </div>
              <div className="grid gap-3 sm:grid-cols-2">
                <div className="rounded-lg border border-border bg-panel2 p-3">
                  <div className="section-label mb-1">Workload composition</div>
                  <StatRow label="Synthetic tasks generated" value={scenario.tasks.length.toLocaleString('en-US')} hint="Generated from seed" />
                  <StatRow label="Total demand tokens" value={`${formatTokens(scenario.totalDemandTokens)} tokens`} />
                  <StatRow label="Seed" value={config.workload.seed} />
                  <StatRow label="Capacity distribution" value={config.workload.capacityDistribution} />
                </div>
                <div className="rounded-lg border border-border bg-panel2 p-3">
                  <div className="section-label mb-1">Illustrative prices</div>
                  <StatRow label="Fixed prepaid cost (paid once)" value={formatMoney(config.workload.prepaidFixedCost, currency, 2)} />
                  <StatRow label="Overflow price" value={`${formatMoney(config.workload.overflowPricePerMillion, currency, 2)} / 1M tokens`} />
                  <StatRow label="Currency" value={currency} />
                  <p className="mt-1.5 text-[11px] leading-snug text-faint">
                    These illustrative prices stay fixed throughout the demo.
                  </p>
                </div>
              </div>
            </div>
          ) : null}

          {step === 1 ? (
            <div className="flex flex-col gap-4">
              <p className="text-[13px] leading-relaxed text-muted">
                A scheduler must decide which arrived task runs in which bucket. Prepaid capacity is paid for up front and expires unused at each bucket
                boundary; work that cannot fit goes to overflow (charged per token) or stays unfinished. Deadlines and priority levels create conflicts.
              </p>
              <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
                <div className="flex flex-col gap-2.5">
                  <div className="flex items-start gap-2.5 rounded-lg border border-border bg-panel2 px-3 py-2.5 text-[12.5px] leading-relaxed text-muted">
                    <AlertTriangle size={15} className="mt-0.5 shrink-0 text-warn" />
                    <p>
                      <span className="font-medium text-text">Time is binding.</span> Work cannot run before it arrives, and a task must finish by its
                      deadline to count as on-time. Prepaid tokens unused in one bucket do not roll over to the next.
                    </p>
                  </div>
                  <div className="flex items-start gap-2.5 rounded-lg border border-border bg-panel2 px-3 py-2.5 text-[12.5px] leading-relaxed text-muted">
                    <AlertTriangle size={15} className="mt-0.5 shrink-0 text-bad" />
                    <p>
                      <span className="font-medium text-text">Overflow costs money.</span> When demand cannot fit prepaid capacity under the chosen
                      order, overflow tokens are charged at the illustrative price. A smaller bill can reflect unfinished work. Compare service before drawing conclusions.
                    </p>
                  </div>
                  <div className="flex items-start gap-2.5 rounded-lg border border-border bg-panel2 px-3 py-2.5 text-[12.5px] leading-relaxed text-muted">
                    <AlertTriangle size={15} className="mt-0.5 shrink-0 text-cyan" />
                    <p>
                      <span className="font-medium text-text">Order changes outcomes.</span> Serving urgent or early-deadline work first can increase
                      overflow or delay flexible work. There is no single best order for every workload — which is why six policies exist.
                    </p>
                  </div>
                </div>
                <div className="rounded-lg border border-border bg-panel2 p-3">
                  <div className="section-label mb-1.5">Available after reservation · {formatTokens(scenario.totalAvailable)} tokens</div>
                  <p className="text-[12px] leading-relaxed text-muted">
                    Compare {formatTokens(scenario.totalDemandTokens)} tokens of incoming demand with capacity after reservation.
                    Retries consume more tokens. Read the next table to see how scheduling changes overflow and delivery.
                  </p>
                  <div className="mt-3 flex flex-wrap gap-1.5">
                    <Badge tone="cyan">Simulation</Badge>
                    <Badge>Synthetic workload</Badge>
                    <Badge tone="warn">Illustrative pricing</Badge>
                    <Badge>Seed {config.workload.seed}</Badge>
                  </div>
                </div>
              </div>
            </div>
          ) : null}

          {step === 2 ? (
            <div className="flex flex-col gap-4">
              <p className="text-[13px] leading-relaxed text-muted">
                Each policy runs on the same synthetic workload as the First-Come First-Served (FCFS) baseline.
                The cost gap is FCFS spend minus policy spend. Relative gaps use FCFS spend as the denominator.
              </p>
              {!reports ? (
                <div className="flex items-center gap-2.5 rounded-lg border border-border bg-panel2 px-3.5 py-3 text-[12.5px] text-muted" role="status">
                  <span className="h-3.5 w-3.5 animate-spin rounded-full border-2 border-borderstrong border-t-accent" aria-hidden="true" />
                  Running FCFS baseline and candidate policies on the current workload…
                </div>
              ) : (
                <>
                  <div className="overflow-x-auto rounded-lg border border-border">
                    <table className="demo-policies w-full border-collapse text-left">
                      <thead>
                        <tr>
                          <th className="th">Policy</th>
                          <th className="th text-right">Estimated cost</th>
                          <th className="th text-right">Cost gap</th>
                          <th className="th text-right">Relative</th>
                          <th className="th text-right">Overflow tokens</th>
                          <th className="th text-right">On-time</th>
                          <th className="th text-right">Unfinished</th>
                          <th className="th text-right">Inspect</th>
                        </tr>
                      </thead>
                      <tbody>
                        {reports.map(({ alg, label, report: r }) => {
                          const cost = r.savings.totalCostSavings;
                          const uf = unfinished(r);
                          const isPicked = activeReport?.alg === alg;
                          return (
                            <tr key={alg} className={isPicked ? 'bg-accentsoft/40' : undefined}>
                              <th scope="row" className="td font-normal">
                                <div className="flex flex-wrap items-center gap-1.5">
                                  <span className="font-medium">{label}</span>
                                  {Math.abs((cost ?? 0) - (bestReport?.report.savings.totalCostSavings ?? 0)) <= 1e-12 ? <Badge>Lowest candidate spend</Badge> : null}
                                  {r.fairness.warning ? <Badge tone="warn">Service differs</Badge> : null}
                                  {isPicked ? <Badge tone="accent">Shown next</Badge> : null}
                                </div>
                              </th>
                              <td data-label="Estimated cost" className="td text-right">{demoCost(r.savings.optimisedCost)}</td>
                              <td data-label="Cost gap" className={`td tabular text-right ${cost !== null && cost < -1e-9 ? 'text-bad' : cost !== null && cost > 1e-9 ? 'text-good' : ''}`}>
                                {demoCost(cost, true)}
                              </td>
                              <td data-label="Relative" className="td text-right">{relativeChange(r.savings.relativeSavings)}</td>
                              <td data-label="Overflow tokens" className="td text-right">{formatInt(r.rowLookup.overflowTokens?.optimised)}</td>
                              <td data-label="On-time" className="td text-right">{formatPercent(r.rowLookup.deadlineCompliance?.optimised, 2)}</td>
                              <td data-label="Unfinished tasks" className="td text-right">{uf.optimised ?? 'N/A'}</td>
                              <td className="td text-right">
                                <button
                                  type="button"
                                  aria-label={`Compare ${label} with FCFS in step 4`}
                                  className="btn btn-secondary btn-sm whitespace-nowrap"
                                  onClick={() => {
                                    setSelectedAlg(alg);
                                    setStep(3);
                                    bodyRef.current?.focus({ preventScroll: true });
                                  }}
                                >
                                  Compare
                                </button>
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                  <p className="text-[11.5px] leading-relaxed text-faint">
                    Badges mark all lowest-spend alternatives on seed {config.workload.seed}. FCFS may still cost less.
                    Multi-objective search selects after six full runs. The other policies dispatch online.
                  </p>
                </>
              )}
            </div>
          ) : null}

          {step === 3 ? (
            <div className="flex flex-col gap-4">
              {!report ? (
                <div className="flex items-center gap-2.5 rounded-lg border border-border bg-panel2 px-3.5 py-3 text-[12.5px] text-muted" role="status">
                  <span className="h-3.5 w-3.5 animate-spin rounded-full border-2 border-borderstrong border-t-accent" aria-hidden="true" />
                  Waiting for the simulations to finish…
                </div>
              ) : (
                <>
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="min-w-0 flex-1 basis-80 text-[13px] font-semibold text-text">
                      First-Come First-Served (FCFS) vs {policy?.label} ({policy?.short})
                      <p className="mt-1 text-xs font-normal text-muted">Same workload, capacity, seeds, deadlines, failures and prices.</p>
                    </div>
                    {reports && reports.length > 1 ? (
                      <label className="flex w-full items-center gap-2 text-xs whitespace-nowrap text-muted sm:w-auto">
                        Inspect policy
                        <select
                          aria-label="Inspect policy"
                          className="input min-w-0 cursor-pointer py-1 text-xs sm:w-36"
                          value={activeReport?.alg ?? ''}
                          onChange={(e) => setSelectedAlg(e.target.value as AlgorithmId)}
                        >
                          {reports.map((r) => (
                            <option key={r.alg} value={r.alg} aria-label={`${r.label} (${algorithmInfo(r.alg).short})`}>
                              {algorithmInfo(r.alg).short}
                            </option>
                          ))}
                        </select>
                      </label>
                    ) : null}
                  </div>

                  <div className={`rounded-lg border px-3.5 py-3 text-[12.5px] leading-relaxed ${negative ? 'border-bad/40 bg-bad/10 text-bad' : report.fairness.warning ? 'border-warn/40 bg-warn/10' : 'border-good/35 bg-good/8 text-text'}`} role="status">
                    {report.fairness.warning && <p className="mb-2 text-warn">{serviceWarning(report.fairness)}</p>}
                    {negative ? (
                      <span className="flex items-start gap-2">
                        <AlertTriangle size={15} className="mt-0.5 shrink-0" />
                        <span>
                          {policy?.short} costs {costRow?.absoluteDiff == null ? 'N/A' : demoCost(Math.abs(costRow.absoluteDiff))} more than FCFS ({relativeChange(costRow?.percentDiff ?? null)} relative to FCFS). Only simulated overflow charges change.
                        </span>
                      </span>
                    ) : (
                      <span className="flex items-start gap-2">
                        {!report.fairness.warning && <CheckCircle2 size={15} className="mt-0.5 shrink-0 text-good" />}
                        <span>
                          Estimated cost moves from {demoCost(report.savings.baselineCost)} to {demoCost(report.savings.optimisedCost)} —
                          a change of {metricValue(costRow, 'absoluteDiff')} ({relativeChange(costRow?.percentDiff ?? null)} relative to FCFS). Only simulated overflow charges change.
                        </span>
                      </span>
                    )}
                  </div>

                  <div className="grid gap-4 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
                    <div className="min-w-0">
                      <div className="overflow-x-auto rounded-lg border border-border">
                        <table className="demo-comparison w-full border-collapse text-left">
                          <thead>
                            <tr>
                              <th className="th">Metric</th>
                              <th className="th text-right" aria-label="First-Come First-Served (FCFS)">FCFS</th>
                              <th className="th text-right" title={policy?.label} aria-label={`${policy?.label} (${policy?.short})`}>{policy?.short}</th>
                              <th className="th text-right">Difference</th>
                            </tr>
                          </thead>
                          <tbody>
                            {metricRows.map(({ label, row }) => (
                              <tr key={label}>
                                <th scope="row" className="td font-medium">{label}</th>
                                <td className="td tabular text-right">{metricValue(row, 'baseline')}</td>
                                <td className="td tabular text-right">{metricValue(row, 'optimised')}</td>
                                <td className={`td tabular text-right ${row?.direction === 'better' ? 'text-good' : row?.direction === 'worse' ? 'text-bad' : ''}`}>
                                  {metricValue(row, 'absoluteDiff')}
                                </td>
                              </tr>
                            ))}
                            <tr>
                              <th scope="row" className="td font-medium">Unfinished tasks</th>
                              <td className="td tabular text-right">{formatInt(reportUnfinished.baseline)}</td>
                              <td className="td tabular text-right">{formatInt(reportUnfinished.optimised)}</td>
                              <td className="td tabular text-right">
                                {reportUnfinished.baseline !== null && reportUnfinished.optimised !== null
                                  ? `${reportUnfinished.optimised - reportUnfinished.baseline > 0 ? '+' : ''}${formatInt(reportUnfinished.optimised - reportUnfinished.baseline)}`
                                  : 'N/A'}
                              </td>
                            </tr>
                          </tbody>
                        </table>
                      </div>
                      <p className="mt-2 text-xs text-muted">Difference = {policy?.short} minus FCFS. Rate differences are in percentage points (pp).</p>
                    </div>
                    <div className="rounded-lg border border-border bg-panel2 p-3">
                      <div className="section-label mb-1">What improved</div>
                      <ul className="flex flex-col gap-1 text-[12px] leading-snug text-muted">
                        {improved.length === 0 ? <li className="text-faint">No metric improved.</li> : null}
                        {improved.map((row) => (
                          <li key={row.key} className="flex gap-1.5">
                            <CheckCircle2 size={12} className="mt-0.5 shrink-0 text-good" /> {row.label} ({metricValue(row, 'absoluteDiff')})
                          </li>
                        ))}
                      </ul>
                      <div className="section-label mt-3 mb-1">What got worse</div>
                      <ul className="flex flex-col gap-1 text-[12px] leading-snug text-muted">
                        {worse.length === 0 ? <li className="text-faint">Nothing got worse among compared metrics.</li> : null}
                        {worse.map((row) => (
                          <li key={row.key} className="flex gap-1.5">
                            <AlertTriangle size={12} className="mt-0.5 shrink-0 text-warn" /> {row.label} ({metricValue(row, 'absoluteDiff')})
                          </li>
                        ))}
                      </ul>
                    </div>
                  </div>

                  <div className="rounded-lg border border-border bg-panel2 p-3">
                    <div className="section-label mb-1">Cumulative estimated cost by bucket</div>
                    <SeriesChart
                      data={chartData}
                      xKey="label"
                      height={210}
                      valueFormatter={(v) => demoCost(v)}
                      yFormatter={(v) => `${currency} ${v >= 1000 ? `${(v / 1000).toFixed(1)}K` : v.toFixed(2)}`}
                      series={[
                        { key: 'baseCost', label: 'FCFS cumulative cost', color: CHART.muted, kind: 'line', strokeDasharray: '5 3' },
                        { key: 'optCost', label: `${policy?.short} cumulative cost`, color: CHART.accent, kind: 'line' },
                      ]}
                    />
                    <ChartNote>Fixed prepaid cost is identical in both runs; the gap comes from modelled overflow expenditure only.</ChartNote>
                  </div>
                </>
              )}
            </div>
          ) : null}

          {step === 4 ? (
            <div className="flex flex-col gap-4">
              <p className="text-[13px] leading-relaxed text-muted">
                Optimising prompts and schedules is only half the job — generated outputs still need checking. This local example validates a structured JSON
                output against user-visible rules. Toggle between the valid and invalid example; no code is executed and nothing is uploaded.
              </p>
              {validation ? (
                <>
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="text-[12px] font-medium text-text">
                      Example: {validation.preset.name}
                    </div>
                    <Segmented<'valid' | 'invalid'>
                      ariaLabel="Choose validation example"
                      value={validationSide}
                      onChange={setValidationSide}
                      options={[
                        { value: 'invalid', label: 'Invalid example' },
                        { value: 'valid', label: 'Valid example' },
                      ]}
                    />
                  </div>
                  <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
                    <div className="overflow-hidden rounded-lg border border-border">
                      <div className="border-b border-border bg-panel2 px-3 py-1.5 text-[11px] font-medium text-muted">
                        {validationSide === 'invalid' ? 'Structurally incomplete output' : 'Structurally valid output'}
                      </div>
                      <pre className="code-block m-0 max-h-[230px] overflow-auto rounded-none border-0 bg-transparent text-[11px]">{validation.document}</pre>
                    </div>
                    <div className="flex flex-col gap-3">
                      {(() => {
                        const r = validationSide === 'invalid' ? validation.invalid : validation.valid;
                        const ok = r.reviewStatus === 'structurally-valid';
                        return (
                          <>
                            <div className={`flex items-start gap-2 rounded-lg border px-3 py-2.5 text-[12.5px] ${ok ? 'border-good/35 bg-good/10 text-good' : 'border-bad/40 bg-bad/10 text-bad'}`} role="status">
                              {ok ? <CheckCircle2 size={16} className="mt-0.5 shrink-0" /> : <XCircle size={16} className="mt-0.5 shrink-0" />}
                              <div>
                                <div className="font-semibold">
                                  {ok ? 'Passed all enabled structural rules' : `${r.summary.failedRules} ${r.summary.failedRules === 1 ? 'rule' : 'rules'} failed · ${r.summary.passedRules} passed · ${r.summary.skippedRules} skipped`}
                                </div>
                                <div className="mt-0.5 text-[11.5px] opacity-90">
                                  {r.summary.totalChecks} value checks · pass rate {r.summary.checkPassRate === null ? 'N/A' : formatPercent(r.summary.checkPassRate)}
                                </div>
                              </div>
                            </div>
                            {!ok ? (
                              <ul className="flex flex-col gap-1.5">
                                {r.failedRules.slice(0, 3).map((fr) => (
                                  <li key={fr.ruleId} className="rounded-md border border-border bg-panel2 px-2.5 py-1.5 text-[11.5px] leading-snug">
                                    <div className="font-medium text-text">{fr.label}</div>
                                    {fr.reasons.slice(0, 2).map((reason, i) => (
                                      <div key={i} className="mt-0.5 text-muted">
                                        <span className="mono text-[10.5px] text-accentstrong">{reason.path}</span> — {reason.message}
                                      </div>
                                    ))}
                                  </li>
                                ))}
                              </ul>
                            ) : null}
                          </>
                        );
                      })()}
                    </div>
                  </div>
                  <div className="flex items-start gap-2 rounded-lg border border-warn/40 bg-warn/10 px-3 py-2.5 text-[11.5px] leading-relaxed text-text">
                    <ShieldCheck size={14} className="mt-0.5 shrink-0 text-warn" />
                    <span>
                      <span className="font-medium">{VALIDATION_DISCLAIMER}</span> Open Output Validation to edit the rules or inspect other datasets.
                    </span>
                  </div>
                </>
              ) : null}
            </div>
          ) : null}

          {step === 5 ? (
            <div className="flex flex-col gap-4">
              {!explore || !activeReport ? (
                <div className="flex items-center gap-2.5 rounded-lg border border-border bg-panel2 px-3.5 py-3 text-[12.5px] text-muted" role="status">
                  <span className="h-3.5 w-3.5 animate-spin rounded-full border-2 border-borderstrong border-t-accent" aria-hidden="true" />
                  Waiting for the simulations to finish…
                </div>
              ) : (
                <>
                  <p className="text-[13px] leading-relaxed text-muted">
                    Now change the assumptions yourself. Each edit rebuilds a fresh deterministic scenario and re-runs the real FCFS baseline and{' '}
                    <span className="font-medium text-text">{activeReport.label}</span> locally — the results below update immediately. These changes are only
                    for this demo and never overwrite your saved experiments or current configuration.
                  </p>
                  <div className="grid gap-4 lg:grid-cols-[minmax(0,0.9fr)_minmax(0,1.1fr)]">
                    <div className="rounded-lg border border-border bg-panel2 p-3.5">
                      <div className="section-label mb-2.5">Editable demo assumptions</div>
                      <div className="flex flex-col gap-3.5">
                        <label className="block text-[12px] text-muted">
                          <span className="flex items-center justify-between gap-2">
                            <span>Flexible workload share</span>
                            <span className="tabular font-medium text-text">{formatPercent(exploreFlex)}</span>
                          </span>
                          <input
                            type="range"
                            min={0}
                            max={1}
                            step={0.05}
                            value={exploreFlex}
                            onChange={(e) => setExploreFlex(Number(e.target.value))}
                            className="mt-1.5 w-full accent-[var(--accent)]"
                            aria-label="Flexible workload share"
                          />
                          <span className="mt-0.5 block text-[10.5px] text-faint">Non-flexible work is committed and stays on its policy behaviour.</span>
                        </label>
                        <label className="block text-[12px] text-muted">
                          <span className="flex items-center justify-between gap-2">
                            <span>Per-attempt failure rate</span>
                            <span className="tabular font-medium text-text">{formatPercent(exploreFailure)}</span>
                          </span>
                          <input
                            type="range"
                            min={0}
                            max={1}
                            step={0.01}
                            value={exploreFailure}
                            onChange={(e) => setExploreFailure(Number(e.target.value))}
                            className="mt-1.5 w-full accent-[var(--accent)]"
                            aria-label="Per-attempt failure rate"
                          />
                          <span className="mt-0.5 block text-[10.5px] text-faint">Retries re-consume tokens and can push work past deadlines.</span>
                        </label>
                        <div className="flex items-end gap-2">
                          <label className="min-w-0 flex-1 text-[12px] text-muted">
                            <span className="field-label">Scenario seed</span>
                            <input
                              type="number"
                              className="input tabular"
                              min={1}
                              max={2147483646}
                              step={1}
                              value={exploreSeed}
                              onChange={(e) => {
                                const n = Number(e.target.value);
                                if (Number.isFinite(n)) setExploreSeed(Math.max(1, Math.min(2147483646, Math.round(n))));
                              }}
                            />
                          </label>
                          <button
                            type="button"
                            className="btn btn-secondary btn-sm"
                            onClick={resetValues}
                            title="Restore demo assumptions"
                          >
                            <RotateCcw size={12} /> Reset values
                          </button>
                        </div>
                      </div>
                      <p className="mt-2.5 text-[11px] leading-snug text-faint">
                        Each edit regenerates this synthetic example locally.
                      </p>
                    </div>

                    <div className="flex flex-col gap-3">
                      <div className="grid gap-2.5 sm:grid-cols-2">
                        <Kpi
                          label="FCFS spend minus candidate"
                          value={demoCost(explore.report.savings.totalCostSavings, true)}
                          sub={`${relativeChange(explore.report.savings.relativeSavings)} relative · seed ${exploreSeed} · ${explore.tasks.toLocaleString('en-US')} tasks`}
                          provenance="estimated"
                          tone={explore.report.fairness.warning ? 'warn' : explore.report.savings.negativeSavings ? 'bad' : 'default'}
                        />
                        <Kpi
                          label="On-time task completion"
                          value={ratePair(explore.report.rowLookup.deadlineCompliance)}
                          sub={`${metricValue(explore.report.rowLookup.deadlineCompliance, 'absoluteDiff')} · baseline → optimised`}
                          provenance="simulated"
                        />
                        <Kpi
                          label="Prepaid capacity utilisation"
                          value={ratePair(explore.report.rowLookup.capacityUtilization)}
                          sub={`${metricValue(explore.report.rowLookup.capacityUtilization, 'absoluteDiff')} · allocation metric, not cash`}
                          provenance="simulated"
                        />
                        <Kpi
                          label="Gross rescue allocation"
                          value={`${formatTokens(explore.recoveredTokens)} tokens`}
                          sub={`${explore.tasksMoved} ${explore.tasksMoved === 1 ? 'task' : 'tasks'} moved by the rescue pass · ${explore.tasks.toLocaleString('en-US')} tasks at seed ${exploreSeed}`}
                          provenance="simulated"
                        />
                      </div>
                      <div className="rounded-lg border border-border bg-panel2 p-3">
                        <div className="section-label mb-1">Interpretation and limitations</div>
                        {explore.report.fairness.warning && <p className="text-xs text-warn">{serviceWarning(explore.report.fairness)}</p>}
                        <p className="text-[11.5px] leading-relaxed text-muted">
                          {explore.report.savings.negativeSavings
                            ? 'Under these edited assumptions the candidate costs more than FCFS. The negative saving is kept as-is.'
                            : (explore.report.savings.totalCostSavings ?? 0) <= 1e-12
                              ? 'Under these edited assumptions the candidate does not beat FCFS on estimated cost (tied or no measurable gain).'
                              : 'Under these edited assumptions the candidate lowers modelled overflow expenditure versus FCFS.'}{' '}
                          Unfinished tasks: {exploreUnfinished.baseline ?? 'N/A'} (FCFS) → {exploreUnfinished.optimised ?? 'N/A'} (candidate) across{' '}
                          {explore.report.rowLookup.completedTasks ? 'the same task population' : 'this run'}.
                          {explore.recoveredTokens === 0
                            ? ' The rescue pass recovered nothing because no arrived, unfinished, flexible, non-urgent work coexisted with expiring unused prepaid capacity in this run.'
                            : ''}
                        </p>
                      </div>
                    </div>
                  </div>
                  <section className="rounded-lg border border-border bg-panel2 p-4 text-[13px] leading-relaxed">
                    <h3 className="mb-1 font-semibold">Research evidence and limitations</h3>
                    <p>Recorded Master B holdout · Standard enterprise · 30 seeds · separate from your edits.
                      PCADS spent USD 0.026121 less per run than FCFS on average and completed 1.73 fewer tasks.
                      No alternative matched task-level service on any seed. These simulations cannot establish provider savings.</p>
                    <button type="button" className="btn btn-secondary btn-sm mt-3" onClick={() => goto('methodology')}>Read methodology</button>
                  </section>
                  <p className="text-xs text-muted">Opening a workspace page leaves this demo and returns to your own experiment.</p>
                  <div className="flex flex-wrap gap-2">
                    <button type="button" className="btn btn-primary btn-sm" onClick={() => goto('comparison')}>
                      Open Before/After Comparison <ArrowRight size={13} />
                    </button>
                    <button type="button" className="btn btn-secondary btn-sm" onClick={() => goto('simulation')}>
                      <FlaskConical size={13} /> Explore Simulation Lab
                    </button>
                    <button type="button" className="btn btn-secondary btn-sm" onClick={() => goto('validation')}>
                      <ShieldCheck size={13} /> Open Output Validation
                    </button>
                    <button type="button" className="btn btn-ghost btn-sm" onClick={() => goto('optimiser')}>
                      <Sparkles size={13} /> Optimise a Prompt
                    </button>
                  </div>
                </>
              )}
            </div>
          ) : null}
        </div>

        {/* Footer controls */}
        <div className="flex flex-wrap items-center justify-between gap-2 border-t border-border bg-panel2/60 px-4 py-3 sm:px-6">
          <div className="flex items-center gap-2 text-[11.5px] text-faint">
            <Badge tone="cyan">Local only</Badge>
            <span className="hidden sm:inline">Deterministic simulations · local calculations</span>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" className="btn btn-ghost btn-sm" onClick={() => {
              resetValues();
              setSelectedAlg(null);
              setValidationSide('invalid');
              setStep(0);
            }} title="Restart from step 1">
              <RotateCcw size={13} /> Restart
            </button>
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              disabled={step === 0}
              onClick={() => setStep((s) => Math.max(0, s - 1))}
            >
              <ArrowLeft size={13} /> Previous
            </button>
            {step < STEPS.length - 1 ? (
              <button
                type="button"
                className="btn btn-primary btn-sm"
                disabled={!stepReady && step >= 2 && step < 5}
                onClick={() => setStep((s) => Math.min(STEPS.length - 1, s + 1))}
              >
                Next <ArrowRight size={13} />
              </button>
            ) : (
              <button type="button" className="btn btn-primary btn-sm" onClick={onClose}>
                Finish demo
              </button>
            )}
          </div>
        </div>
      </div>
    </div>, document.body,
  );
}
