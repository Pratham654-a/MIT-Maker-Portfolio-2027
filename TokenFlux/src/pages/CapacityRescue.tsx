import { useEffect, useMemo, useState } from 'react';
import { AlertTriangle, CheckCircle2, Download, FileSearch, Search, X } from 'lucide-react';
import { ALGORITHMS, DEFAULT_OBJECTIVE_WEIGHTS, type AlgorithmId } from '../engine/scheduler/model';
import { rescueExample } from '../engine/scenarioBuild';
import { runAlgorithm } from '../engine/scheduler/algorithms';
import { buildRescueReport, rescueReportToText, RESCUE_ELIGIBILITY_CRITERIA } from '../engine/rescue';
import {
  buildDecisionTraces,
  decisionTracesToCsv,
  filterDecisionTraces,
  TRACE_OBSERVED_VS_INFERRED_NOTE,
  TRACE_REASON_LABELS,
  TRACE_REASON_ORDER,
  type DecisionTrace,
  type TraceReasonCategory,
} from '../engine/traces';
import { buildScenario } from '../engine/scenarioBuild';
import { formatMoney, formatPercent, formatTokens } from '../engine/finance';
import { useExperiment } from '../store/ExperimentContext';
import { Badge, Kpi, PageHeader, Panel, Segmented, SelectField, StatRow, TableWrap } from '../components/ui';
import { CHART, ChartNote, SeriesChart } from '../components/charts';
import { downloadTextFile } from '../lib/download';

type Tab = 'rescue' | 'traces';

export default function CapacityRescue() {
  const { config: current, customTasks: imported, toast } = useExperiment();
  const [example, setExample] = useState(false);
  const config = example ? { ...current, name: 'Two-task rescue example', weights: DEFAULT_OBJECTIVE_WEIGHTS } : current;
  const customTasks = example ? null : imported;
  const [tab, setTab] = useState<Tab>('rescue');
  const [algorithm, setAlgorithm] = useState<AlgorithmId>('multi-objective');

  const scenario = useMemo(
    () => example ? rescueExample() : buildScenario(config.workload, customTasks, config.events),
    [example, config.workload, config.events, customTasks],
  );
  const P = scenario.buckets.length;
  const currency = scenario.config.currency;

  const rescue = useMemo(
    () =>
      buildRescueReport({
        scenario,
        algorithm,
        weights: config.weights,
        scenarioName: config.name,
        taskSource: customTasks ? 'imported' : 'generated',
      }),
    [scenario, algorithm, config.weights, config.name, customTasks],
  );

  // ---- Decision traces (computed only when the traces tab is active) ----
  const traceBundle = useMemo(() => {
    if (tab !== 'traces') return null;
    const baseline = runAlgorithm('fcfs', scenario, { includeDetails: true, weights: config.weights });
    const result = runAlgorithm(algorithm, scenario, { includeDetails: true, weights: config.weights, rescueExpiring: true });
    return buildDecisionTraces({ scenario, result, baseline, maxTraces: 2000, maxEntriesPerTask: 64 });
  }, [tab, scenario, algorithm, config.weights]);

  const [reasonFilter, setReasonFilter] = useState<TraceReasonCategory | 'all'>('all');
  const [priorityFilter, setPriorityFilter] = useState<'all' | '1' | '2' | '3' | '4' | '5'>('all');
  const [statusFilter, setStatusFilter] = useState<'all' | 'completed' | 'failed' | 'deferred'>('all');
  const [windowStart, setWindowStart] = useState(0);
  const [windowEnd, setWindowEnd] = useState(Math.max(0, P - 1));
  const [search, setSearch] = useState('');
  const [visibleCount, setVisibleCount] = useState(40);
  const [selected, setSelected] = useState<DecisionTrace | null>(null);

  useEffect(() => {
    setWindowEnd(Math.max(0, P - 1));
    setWindowStart(0);
  }, [P]);

  useEffect(() => {
    if (!selected) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setSelected(null);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [selected]);

  useEffect(() => {
    setVisibleCount(40);
    setSelected(null);
  }, [reasonFilter, priorityFilter, statusFilter, windowStart, windowEnd, search, algorithm]);

  const filteredTraces = useMemo(() => {
    if (!traceBundle) return [];
    return filterDecisionTraces(traceBundle.traces, {
      reason: reasonFilter,
      priority: priorityFilter === 'all' ? 'all' : Number(priorityFilter),
      status: statusFilter,
      search,
      windowStart,
      windowEnd,
    });
  }, [traceBundle, reasonFilter, priorityFilter, statusFilter, search, windowStart, windowEnd]);

  const traceChartData = filteredTraces.slice(0, 200).map((t) => ({
    label: t.taskId,
    prepaidTokens: t.prepaidTokens,
    overflowTokens: t.overflowTokens,
    rescueTokens: t.rescueTokens,
  }));

  const service = rescue.serviceQuality;
  const checks = rescue.verification.checks;
  const allChecksOk = checks.every((c) => c.ok);
  const improvement = rescue.utilisation.improvementPpVsBaseline;
  const expReduction = rescue.expenditure.modelledExpenditureReduction;
  const expReductionAfter = rescue.expenditure.modelledExpenditureReductionAfterRescue;

  return (
    <div className="fade-in">
      <PageHeader
        title="Capacity Rescue & Decision Traces"
        badge={<Badge tone="cyan">Deterministic · local</Badge>}
        description="Analyse whether prepaid capacity that would expire unused can be assigned to eligible arrived flexible work without exceeding capacity, arriving before a task exists, double-using capacity, or creating artificial capacity. The second tab explains scheduling decisions from the recorded simulator state."
        actions={
          <>
            <SelectField
              label="Scheduling policy"
              value={algorithm}
              onChange={(v) => setAlgorithm(v as AlgorithmId)}
              options={ALGORITHMS.map((a) => ({ value: a.id, label: a.label }))}
            />
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={() => {
                downloadTextFile(`tokenflux-capacity-rescue-${algorithm}.txt`, rescueReportToText(rescue), 'text/plain;charset=utf-8');
                toast('Capacity rescue report downloaded.', 'success');
              }}
            >
              <Download size={13} /> Rescue report
            </button>
          </>
        }
      />

      <div className="mb-4 flex flex-wrap items-center gap-3 rounded-lg border border-border bg-panel p-3 text-xs text-muted">
        <button type="button" className="btn btn-secondary btn-sm" onClick={() => {
          setExample(!example);
          if (!example) setAlgorithm('pcads');
          setSelected(null);
          setTab('rescue');
        }}>{example ? 'Return to current workload' : 'Try two-task rescue example'}</button>
        <span className="min-w-0 flex-1 basis-60">
          {example ? 'Both tasks arrive in bucket 0. Urgent work uses 40 of 100 tokens. PCADS can defer the flexible 150-token task to a 500-token bucket. Rescue can use the remaining 60 now. Compare gross allocations with net expiry below.' : 'Explore a fixed example without changing your experiment.'}
          {' '}Traces show the run with rescue enabled.
        </span>
      </div>
      <div className="mb-4 flex flex-wrap items-center justify-between gap-2">
        <Segmented<Tab>
          ariaLabel="Capacity rescue views"
          value={tab}
          onChange={setTab}
          options={[
            { value: 'rescue', label: 'Capacity rescue' },
            { value: 'traces', label: 'Decision traces' },
          ]}
        />
        <span className="text-[12px] text-muted">
          {config.name} · {scenario.tasks.length.toLocaleString('en-US')} tasks · seed {scenario.config.seed} · {currency}
        </span>
      </div>

      {tab === 'rescue' ? (
        <>
          <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <Kpi
              label="Expired unused (FCFS)"
              value={formatTokens(rescue.capacity.baselineExpiredUnused)}
              sub={`of ${formatTokens(rescue.capacity.totalPrepaidAvailable)} available prepaid tokens`}
              provenance="simulated"
            />
            <Kpi
              label="Expired unused (optimised)"
              value={formatTokens(rescue.capacity.optimisedExpiredUnused)}
              sub={`${formatTokens(rescue.capacity.netExpiredReductionVsBaseline)} less expiry than FCFS (policy only)`}
              provenance="simulated"
            />
            <Kpi
              label="Recovered by rescue pass"
              value={formatTokens(rescue.capacity.recoveredCapacity)}
              sub={`Gross allocation · ${rescue.tasks.rescuedTasksMoved} task(s) moved · net horizon expiry reduction ${formatTokens(rescue.capacity.netExpiredReductionByRescue)}`}
              provenance="simulated"
              tone={rescue.capacity.recoveredCapacity > 0 ? 'good' : 'default'}
            />
            <Kpi
              label="Modelled expenditure reduction"
              value={formatMoney(expReduction, currency)}
              sub={`After rescue: ${formatMoney(expReductionAfter, currency)} · illustrative estimate`}
              provenance="estimated"
              tone={expReduction < -1e-9 ? 'bad' : expReduction > 1e-9 ? 'good' : 'default'}
            />
          </div>

          {rescue.capacity.recoveredCapacity <= 0 ? (
            <div className="mt-4">
              <Panel title="Why no capacity was recovered here" subtitle="Honest explanation from the actual simulation state.">
                <div className="flex items-start gap-2.5 rounded-lg border border-border bg-panel2 p-3 text-[12.5px] leading-relaxed text-muted">
                  <AlertTriangle size={15} className="mt-0.5 shrink-0 text-warn" />
                  <div>
                    <p>{rescue.eligibility.explanation}</p>
                    <p className="mt-1.5">
                      Rescued tasks must have arrived, still be unfinished, be flexible, be non-urgent (priority 1–3) and have a deadline at or after the
                      current bucket. Only prepaid tokens already sitting unused in that bucket are used. The built-in greedy policies process every ready
                      task they can with prepaid capacity, so expiring unused capacity rarely coexists with eligible work; the rescue pass cannot invent
                      work or reopen expired capacity.
                    </p>
                    <p className="mt-1.5 text-faint">
                      Utilisation improvement ({improvement >= 0 ? '+' : ''}
                      {improvement.toFixed(2)} pp) is a modelled allocation change and is shown separately from expenditure. A utilisation gain is never presented
                      as cash.
                    </p>
                  </div>
                </div>
              </Panel>
            </div>
          ) : null}

          <div className="mt-4 grid gap-4 xl:grid-cols-2">
            <Panel
              title="Expired capacity and rescue by bucket"
              subtitle="Unused prepaid capacity that expires at each bucket boundary, before and after the rescue pass, with tokens recovered in that bucket."
            >
              <SeriesChart
                data={rescue.periods.map((p) => ({
                  label: p.label,
                  baselineExpired: p.baselineExpired,
                  optimisedExpired: p.optimisedExpired,
                  afterRescueExpired: p.optimisedExpiredAfterRescue,
                  recovered: p.recoveredTokens,
                }))}
                xKey="label"
                height={270}
                yFormatter={(v) => formatTokens(v)}
                valueFormatter={(v) => `${formatTokens(v)} tokens`}
                series={[
                  { key: 'baselineExpired', label: 'FCFS expired unused', color: CHART.bad, kind: 'bar' },
                  { key: 'optimisedExpired', label: 'Optimised expired (before rescue)', color: CHART.warn, kind: 'bar' },
                  { key: 'recovered', label: 'Recovered by rescue', color: CHART.good, kind: 'line' },
                ]}
              />
              <ChartNote>
                Recovery uses only tokens that would otherwise expire in the same bucket. It never uses overflow and never adds capacity.
              </ChartNote>
            </Panel>

            <Panel title="Service-quality and expenditure effects" subtitle="Before (policy without rescue) vs after (policy with rescue) on the same scenario.">
              <div className="grid gap-2 sm:grid-cols-2">
                <StatRow label="Completion rate" value={`${formatPercent(service.before.completionRate)} → ${formatPercent(service.after.completionRate)}`} hint={`Δ ${(service.completionRateDelta * 100).toFixed(2)} pp`} />
                <StatRow label="Deadline compliance" value={`${formatPercent(service.before.deadlineCompliance)} → ${formatPercent(service.after.deadlineCompliance)}`} hint={`Δ ${(service.deadlineComplianceDelta * 100).toFixed(2)} pp`} />
                <StatRow label="Deadline violations" value={`${service.before.deadlineViolations} → ${service.after.deadlineViolations}`} hint={`Δ ${service.deadlineViolationsDelta}`} />
                <StatRow label="Deferred tasks" value={`${service.before.deferredTasks} → ${service.after.deferredTasks}`} />
                <StatRow label="Expired unused prepaid (total horizon)" value={`${formatTokens(rescue.capacity.optimisedExpiredUnused)} → ${formatTokens(rescue.capacity.optimisedExpiredAfterRescue)} (net ${formatTokens(rescue.capacity.netExpiredReductionByRescue)})`} hint="Gross recovered tokens can exceed net horizon expiry reduction if earlier rescue leaves more slack later." />
                <StatRow label="Total estimated cost" value={`${formatMoney(service.before.totalEstimatedCost, currency)} → ${formatMoney(service.after.totalEstimatedCost, currency)}`} hint={`Δ ${formatMoney(service.totalEstimatedCostDelta, currency)}`} />
                <StatRow label="Tasks accelerated / newly completed" value={`${rescue.tasks.acceleratedTasks} / ${rescue.tasks.newlyCompletedTasks}`} hint={`${rescue.tasks.additionallyDelayedTasks} delayed · ${rescue.tasks.additionalDelayBuckets} extra waiting buckets`} />
              </div>
              <p className="mt-3 text-[12px] leading-relaxed text-muted">
                Rescue alone changed overflow by {formatTokens(rescue.expenditure.rescueOverflowDelta)} tokens
                and spend by {formatMoney(rescue.expenditure.rescueSpendDelta, currency, 6)} (before minus after).
                Remaining unused capacity had no eligible work at rescue time. FCFS minus policy overflow before rescue is <span className="tabular font-medium text-text">{formatTokens(rescue.expenditure.overflowTokensAvoided)}</span>. Modelled
                expenditure reduction (policy level) is <span className="tabular font-medium text-text">{formatMoney(expReduction, currency)}</span> before rescue
                and <span className="tabular font-medium text-text">{formatMoney(expReductionAfter, currency)}</span> after rescue. These are illustrative estimates,
                not realised cash; capacity utilisation improvement ({improvement >= 0 ? '+' : ''}
                {improvement.toFixed(2)} pp) is reported separately from expenditure.
              </p>
              {service.notes.length > 0 ? (
                <ul className="mt-2 flex list-disc flex-col gap-1 pl-4 text-[11.5px] leading-relaxed text-faint">
                  {service.notes.map((n, i) => (
                    <li key={i}>{n}</li>
                  ))}
                </ul>
              ) : null}
            </Panel>
          </div>

          <div className="mt-4 grid gap-4 xl:grid-cols-2">
            <Panel title="Per-bucket rescue evidence" subtitle="Every bucket is listed, including buckets where nothing could be rescued.">
              <TableWrap maxHeight={320}>
                <table className="w-full min-w-[620px] border-collapse text-left">
                  <thead>
                    <tr>
                      <th className="th">Bucket</th>
                      <th className="th text-right">Available</th>
                      <th className="th text-right">Baseline expired</th>
                      <th className="th text-right">Optimised expired</th>
                      <th className="th text-right">After rescue</th>
                      <th className="th text-right">Recovered</th>
                      <th className="th">Explanation</th>
                    </tr>
                  </thead>
                  <tbody>
                    {rescue.periods.map((p) => (
                      <tr key={p.period}>
                        <td className="td font-medium">{p.label}</td>
                        <td className="td tabular text-right">{formatTokens(p.prepaidAvailable)}</td>
                        <td className="td tabular text-right">{formatTokens(p.baselineExpired)}</td>
                        <td className="td tabular text-right">{formatTokens(p.optimisedExpired)}</td>
                        <td className="td tabular text-right">{formatTokens(p.optimisedExpiredAfterRescue)}</td>
                        <td className={`td tabular text-right ${p.recoveredTokens > 0 ? 'font-semibold text-good' : ''}`}>{formatTokens(p.recoveredTokens)}</td>
                        <td className="td max-w-[260px] text-[11.5px] text-muted">{p.explanation}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </TableWrap>
              {rescue.tasks.rescuedEntries.length > 0 ? (
                <div className="mt-3">
                  <div className="section-label mb-1.5">Rescued entries</div>
                  <div className="flex flex-wrap gap-1.5">
                    {rescue.tasks.rescuedEntries.slice(0, 24).map((e, i) => (
                      <Badge key={`${e.taskId}-${i}`} tone="good">
                        {e.taskId} · {formatTokens(e.tokens)} · deadline {e.deadline} · P{e.priority}
                      </Badge>
                    ))}
                  </div>
                </div>
              ) : null}
            </Panel>

            <Panel title="Eligibility and verification" subtitle="Why a task can or cannot be rescued, and automated invariant checks on this run.">
              <div className="section-label mb-1.5">Eligibility criteria</div>
              <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
                {RESCUE_ELIGIBILITY_CRITERIA.map((c, i) => (
                  <li key={i}>{c}</li>
                ))}
              </ul>
              <div className="section-label mt-4 mb-1.5">Automated verification checks</div>
              <div className="flex flex-col gap-1.5">
                {checks.map((c) => (
                  <div key={c.name} className="flex items-start gap-2 rounded-lg border border-border bg-panel2 px-2.5 py-2 text-[12px]">
                    {c.ok ? <CheckCircle2 size={14} className="mt-0.5 shrink-0 text-good" /> : <AlertTriangle size={14} className="mt-0.5 shrink-0 text-bad" />}
                    <div className="min-w-0">
                      <div className="font-medium text-text">{c.name}</div>
                      <div className="text-[11px] leading-snug text-muted">{c.detail}</div>
                    </div>
                  </div>
                ))}
              </div>
              <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
                All checks passed: <span className={allChecksOk ? 'font-medium text-good' : 'font-medium text-bad'}>{allChecksOk ? 'yes' : 'no'}</span>. Checks compare
                schedule entries and bucket totals of the runs; they are conservation/invariant checks on the simulator output, not a proof about real systems.
              </p>
              <div className="mt-3 flex flex-col gap-1">
                {rescue.notes.map((n, i) => (
                  <p key={i} className="text-[11.5px] leading-relaxed text-faint">
                    • {n}
                  </p>
                ))}
              </div>
            </Panel>
          </div>
        </>
      ) : (
        <>
          {traceBundle ? (
            <>
              <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
                <Kpi
                  label="Traces retained"
                  value={`${traceBundle.traces.length.toLocaleString('en-US')}`}
                  sub={`of ${traceBundle.totalTasks.toLocaleString('en-US')} tasks · max ${traceBundle.maxTraces.toLocaleString('en-US')}${traceBundle.truncated ? ' · TRUNCATED' : ''}`}
                  provenance="simulated"
                />
                <Kpi label="Policy" value={traceBundle.algorithmLabel} sub={`Counterfactual baseline: FCFS`} provenance="simulated" />
                <Kpi label="Rows after filters" value={`${filteredTraces.length.toLocaleString('en-US')}`} sub="Table renders in bounded pages of 40 rows" provenance="simulated" />
                <Kpi
                  label="Data quality"
                  value="Observed + inferred"
                  sub="Reasons inferred from service order; costs are attributed overflow tokens only"
                  provenance="simulated"
                />
              </div>

              {traceBundle.truncationNotice ? (
                <div className="mt-3 rounded-lg border border-warn/40 bg-warn/10 px-3 py-2 text-[12px] text-warn">{traceBundle.truncationNotice}</div>
              ) : null}

              <div className="mt-4">
                <Panel
                  title="Decision trace explorer"
                  subtitle="Search and filter task-level traces built from actual schedule entries, bucket totals and outcomes. Click a row to open the task drawer."
                  actions={
                    <button
                      type="button"
                      className="btn btn-secondary btn-sm"
                      onClick={() => {
                        downloadTextFile(`tokenflux-decision-traces-${algorithm}.csv`, decisionTracesToCsv(filteredTraces), 'text/csv;charset=utf-8');
                        toast('Filtered decision traces downloaded as CSV.', 'success');
                      }}
                    >
                      <Download size={13} /> Export filtered CSV
                    </button>
                  }
                >
                  <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
                    <div className="min-w-0 sm:col-span-2 lg:col-span-1">
                      <label className="field-label" htmlFor="trace-search">
                        Search
                      </label>
                      <div className="relative">
                        <Search size={13} className="pointer-events-none absolute top-1/2 left-2.5 -translate-y-1/2 text-faint" />
                        <input id="trace-search" className="input pl-8" value={search} onChange={(e) => setSearch(e.target.value)} placeholder="Task id, reason, category…" />
                      </div>
                    </div>
                    <SelectField
                      label="Reason category"
                      value={reasonFilter}
                      onChange={(v) => setReasonFilter(v as TraceReasonCategory | 'all')}
                      options={[{ value: 'all' as const, label: 'All reasons' }, ...TRACE_REASON_ORDER.map((r) => ({ value: r, label: TRACE_REASON_LABELS[r] }))]}
                    />
                    <SelectField
                      label="Priority"
                      value={priorityFilter}
                      onChange={(v) => setPriorityFilter(v as typeof priorityFilter)}
                      options={[
                        { value: 'all', label: 'All priorities' },
                        { value: '5', label: 'P5 — highest' },
                        { value: '4', label: 'P4 — urgent' },
                        { value: '3', label: 'P3' },
                        { value: '2', label: 'P2' },
                        { value: '1', label: 'P1 — lowest' },
                      ]}
                    />
                    <SelectField
                      label="Status"
                      value={statusFilter}
                      onChange={(v) => setStatusFilter(v as typeof statusFilter)}
                      options={[
                        { value: 'all', label: 'All statuses' },
                        { value: 'completed', label: 'Completed' },
                        { value: 'deferred', label: 'Deferred' },
                        { value: 'failed', label: 'Failed' },
                      ]}
                    />
                    <div className="grid grid-cols-2 gap-2">
                      <SelectField
                        label="Window start"
                        value={String(windowStart)}
                        onChange={(v) => setWindowStart(Math.min(Number(v), windowEnd))}
                        options={Array.from({ length: P }, (_, i) => ({ value: String(i), label: `Bucket ${i}` }))}
                      />
                      <SelectField
                        label="Window end"
                        value={String(windowEnd)}
                        onChange={(v) => setWindowEnd(Math.max(Number(v), windowStart))}
                        options={Array.from({ length: P }, (_, i) => ({ value: String(i), label: `Bucket ${i}` }))}
                      />
                    </div>
                  </div>

                  <div className="mt-3 flex flex-wrap gap-1.5">
                    {TRACE_REASON_ORDER.map((r) => (
                      <button
                        key={r}
                        type="button"
                        onClick={() => setReasonFilter(reasonFilter === r ? 'all' : r)}
                        className={`badge cursor-pointer ${reasonFilter === r ? 'border-accent bg-accentsoft text-accentstrong' : 'border-borderstrong bg-panel2 text-muted hover:text-text'}`}
                        aria-pressed={reasonFilter === r}
                      >
                        {TRACE_REASON_LABELS[r]} · {traceBundle.reasonCounts[r]}
                      </button>
                    ))}
                  </div>

                  <div className="mt-3 overflow-x-auto rounded-lg border border-border">
                    <table className="w-full min-w-[900px] border-collapse text-left">
                      <thead>
                        <tr>
                          <th className="th">Task</th>
                          <th className="th">Status</th>
                          <th className="th text-right">Priority</th>
                          <th className="th text-right">Tokens</th>
                          <th className="th text-right">Arrival → completion</th>
                          <th className="th text-right">Deadline</th>
                          <th className="th text-right">Prepaid</th>
                          <th className="th text-right">Overflow</th>
                          <th className="th">Reasons (observed + inferred)</th>
                          <th className="th text-right">Attributed cost</th>
                        </tr>
                      </thead>
                      <tbody>
                        {filteredTraces.slice(0, visibleCount).map((t) => (
                          <tr
                            key={t.taskId}
                            className="cursor-pointer hover:bg-panel2"
                            onClick={() => setSelected(t)}
                            tabIndex={0}
                            onKeyDown={(e) => {
                              if (e.key === 'Enter' || e.key === ' ') {
                                e.preventDefault();
                                setSelected(t);
                              }
                            }}
                            aria-label={`Open decision trace for ${t.taskId}`}
                          >
                            <td className="td">
                              <div className="mono text-[11.5px] font-medium">{t.taskId}</div>
                              <div className="text-[10.5px] text-faint">{t.category}</div>
                            </td>
                            <td className="td">
                              <Badge tone={t.status === 'completed' ? (t.onTime ? 'good' : 'warn') : t.status === 'failed' ? 'bad' : 'neutral'}>
                                {t.status}
                                {t.status === 'completed' ? (t.onTime ? ' · on time' : ' · late') : ''}
                              </Badge>
                            </td>
                            <td className="td tabular text-right">{t.priority}</td>
                            <td className="td tabular text-right">{formatTokens(t.tokens)}</td>
                            <td className="td tabular text-right">
                              {t.originalTime} → {t.newTime === null ? '—' : t.newTime}
                            </td>
                            <td className="td tabular text-right">{t.deadline}</td>
                            <td className="td tabular text-right">{formatTokens(t.prepaidTokens)}</td>
                            <td className="td tabular text-right">{formatTokens(t.overflowTokens)}</td>
                            <td className="td max-w-[260px] text-[11.5px] leading-snug text-muted">{t.reasonText}</td>
                            <td className="td tabular text-right">{formatMoney(t.overflowCostAttributed, currency)}</td>
                          </tr>
                        ))}
                        {filteredTraces.length === 0 ? (
                          <tr>
                            <td colSpan={10} className="td py-6 text-center text-muted">
                              No traces match the current filters.
                            </td>
                          </tr>
                        ) : null}
                      </tbody>
                    </table>
                  </div>
                  <div className="mt-2 flex flex-wrap items-center justify-between gap-2">
                    <span className="text-[11.5px] text-faint">
                      Showing {Math.min(visibleCount, filteredTraces.length)} of {filteredTraces.length} filtered trace(s).
                    </span>
                    {visibleCount < filteredTraces.length ? (
                      <button type="button" className="btn btn-secondary btn-sm" onClick={() => setVisibleCount((n) => Math.min(500, n + 40))}>
                        Show 40 more
                      </button>
                    ) : null}
                  </div>

                  {traceChartData.length > 0 ? (
                    <div className="mt-4">
                      <div className="section-label mb-1.5">Token attribution for first {traceChartData.length} filtered trace(s)</div>
                      <SeriesChart
                        data={traceChartData}
                        xKey="label"
                        height={220}
                        yFormatter={(v) => formatTokens(v)}
                        valueFormatter={(v) => `${formatTokens(v)} tokens`}
                        series={[
                          { key: 'prepaidTokens', label: 'Prepaid tokens', color: CHART.accent, kind: 'bar', stackId: 'tok' },
                          { key: 'overflowTokens', label: 'Overflow tokens', color: CHART.bad, kind: 'bar', stackId: 'tok' },
                          { key: 'rescueTokens', label: 'Rescue tokens', color: CHART.good, kind: 'bar', stackId: 'tok' },
                        ]}
                      />
                    </div>
                  ) : null}
                </Panel>
              </div>
            </>
          ) : null}
        </>
      )}

      {tab === 'traces' ? (
        <div className="mt-4 flex items-start gap-2.5 rounded-xl border border-border bg-panel px-4 py-3 text-[12px] leading-relaxed text-muted">
          <FileSearch size={15} className="mt-0.5 shrink-0 text-accentstrong" />
          <div>
            <p>{TRACE_OBSERVED_VS_INFERRED_NOTE}</p>
            <p className="mt-1 text-faint">
              Per-task savings claims are made only when a valid counterfactual exists (baseline FCFS on the identical scenario). Attributed cost covers overflow
              tokens only; the prepaid fixed fee is not allocated per task. Traces are bounded: at most 2,000 tasks and 64 schedule entries per task are examined.
            </p>
          </div>
        </div>
      ) : null}

      {/* Task drawer */}
      {selected ? (
        <div className="fixed inset-0 z-50 flex justify-end" role="dialog" aria-modal="true" aria-label={`Decision trace for ${selected.taskId}`}>
          <button type="button" className="absolute inset-0 cursor-default bg-black/55 backdrop-blur-[1px]" aria-label="Close task drawer" onClick={() => setSelected(null)} />
          <div className="relative flex h-full w-full max-w-[520px] flex-col overflow-y-auto border-l border-borderstrong bg-panel shadow-2xl">
            <div className="sticky top-0 z-10 flex items-start justify-between gap-3 border-b border-border bg-panel px-4 py-3">
              <div className="min-w-0">
                <div className="section-label">Decision trace</div>
                <h2 className="mono mt-0.5 text-[15px] font-semibold text-text">{selected.taskId}</h2>
                <div className="mt-0.5 text-[11.5px] text-muted">
                  {selected.category} · priority {selected.priority} · {selected.flexible ? 'flexible' : 'non-flexible'} · {formatTokens(selected.tokens)} tokens
                </div>
              </div>
              <button type="button" className="btn btn-ghost !p-1.5" onClick={() => setSelected(null)} aria-label="Close task drawer">
                <X size={16} />
              </button>
            </div>
            <div className="flex flex-col gap-4 p-4">
              <div className="flex flex-wrap gap-1.5">
                {selected.reasons.map((r) => (
                  <Badge key={r} tone="accent">
                    {TRACE_REASON_LABELS[r]}
                  </Badge>
                ))}
              </div>
              <div className="grid grid-cols-2 gap-2">
                <StatRow label="Original arrival" value={`Bucket ${selected.originalTime}`} />
                <StatRow label="New completion / last use" value={selected.newTime === null ? 'Never executed' : `Bucket ${selected.newTime}`} />
                <StatRow label="Deadline" value={`Bucket ${selected.deadline}`} />
                <StatRow label="Status" value={`${selected.status}${selected.status === 'completed' ? (selected.onTime ? ' (on time)' : ' (late)') : ''}`} />
                <StatRow label="Attempts / failed" value={`${selected.attempts} / ${selected.failedAttempts}`} />
                <StatRow label="Scheduled buckets" value={selected.scheduledPeriods.length > 0 ? selected.scheduledPeriods.join(', ') : '—'} />
                <StatRow label="Prepaid tokens" value={formatTokens(selected.prepaidTokens)} />
                <StatRow label="Overflow tokens" value={formatTokens(selected.overflowTokens)} />
                <StatRow label="Rescue tokens" value={formatTokens(selected.rescueTokens)} />
                <StatRow label="Retry tokens" value={formatTokens(selected.retryTokens)} />
              </div>

              <div>
                <div className="section-label mb-1.5">Observed (from recorded state)</div>
                <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
                  {selected.observed.map((o, i) => (
                    <li key={i}>{o}</li>
                  ))}
                </ul>
              </div>
              <div>
                <div className="section-label mb-1.5">Inferred (from service order)</div>
                {selected.inferred.length === 0 ? (
                  <p className="text-[12px] text-faint">No ordering inference was triggered for this task.</p>
                ) : (
                  <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
                    {selected.inferred.map((o, i) => (
                      <li key={i}>{o}</li>
                    ))}
                  </ul>
                )}
              </div>
              <div>
                <div className="section-label mb-1.5">Policy-recorded decisions</div>
                {selected.recordedDecisions.length === 0 ? (
                  <p className="text-[12px] text-faint">
                    No policy decisions were recorded for this task (FCFS/EDF/priority/best-fit do not emit decision records; multi-objective records only its selected run meta). Use PCADS or the rescue pass to inspect recorded decisions.
                  </p>
                ) : (
                  <ol className="flex flex-col gap-1.5 text-[12px] leading-relaxed text-muted">
                    {selected.recordedDecisions.map((d, i) => (
                      <li key={i} className="rounded-lg border border-border bg-panel2 px-3 py-2">
                        <span className="mono text-[11px] text-accentstrong">B{d.period} · {d.action}</span>
                        <span className="block">{d.reason}</span>
                        {d.alternative ? <span className="block text-[11px] text-faint">Alternative considered: {d.alternative}</span> : null}
                      </li>
                    ))}
                  </ol>
                )}
              </div>
              <div>
                <div className="section-label mb-1.5">Binding constraints</div>
                <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
                  {selected.bindingConstraints.map((o, i) => (
                    <li key={i}>{o}</li>
                  ))}
                </ul>
              </div>
              <div>
                <div className="section-label mb-1.5">Cost attribution (overflow tokens only)</div>
                <div className="rounded-lg border border-border bg-panel2 p-3 text-[12px] leading-relaxed text-muted">
                  <div className="tabular text-text">
                    {formatTokens(selected.costAttribution.overflowTokens)} overflow tokens → {formatMoney(selected.costAttribution.overflowCost, currency)} attributed
                  </div>
                  <p className="mt-1 text-[11.5px] text-faint">{selected.costAttribution.note}</p>
                </div>
              </div>
              <div>
                <div className="section-label mb-1.5">Counterfactual vs FCFS baseline</div>
                {selected.counterfactual ? (
                  <div className="rounded-lg border border-border bg-panel2 p-3 text-[12px] leading-relaxed text-muted">
                    <div className="grid grid-cols-2 gap-2">
                      <StatRow label="Baseline status" value={selected.counterfactual.baselineStatus} />
                      <StatRow label="Baseline completion" value={selected.counterfactual.baselineCompletedAt === null ? 'unfinished' : `bucket ${selected.counterfactual.baselineCompletedAt}`} />
                      <StatRow label="Baseline overflow tokens" value={formatTokens(selected.counterfactual.baselineOverflowTokens)} />
                      <StatRow label="Attributed cost difference" value={formatMoney(selected.counterfactual.attributedCostDifference, currency)} />
                    </div>
                    <p className="mt-2 text-[11.5px] text-faint">{selected.counterfactual.note}</p>
                  </div>
                ) : (
                  <p className="text-[12px] text-faint">No valid baseline result is available for a counterfactual comparison.</p>
                )}
              </div>
            </div>
          </div>
        </div>
      ) : null}
    </div>
  );
}
