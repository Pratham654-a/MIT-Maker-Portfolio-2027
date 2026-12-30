import { useMemo, useRef, useState } from 'react';
import { Download, Eye, FileUp, Play, Plus, Trash2, X } from 'lucide-react';
import {
  ALGORITHMS,
  DEFAULT_OBJECTIVE_WEIGHTS,
  FAILURE_EVENT_TYPES,
  algorithmInfo,
  type AlgorithmId,
  type FailureEvent,
  type FailureEventType,
  type TaskOutcome,
} from '../engine/scheduler/model';
import { SCENARIO_PRESETS, presetById } from '../engine/scenarios';
import {
  ARRIVAL_PROFILES,
  CAPACITY_DISTRIBUTIONS,
  MAX_IMPORT_BYTES,
  TASK_COUNT_OPTIONS,
  generateWorkload,
  parseWorkloadFile,
  summarizeWorkload,
  type ArrivalProfile,
  type CapacityDistribution,
  type Task,
} from '../engine/workload';
import { formatInt, formatMoney, formatNumber, formatPercent, formatTokens } from '../engine/finance';
import { useExperiment } from '../store/ExperimentContext';
import { useSimulationWorker, type SingleRunOutput } from '../lib/useSimulationWorker';
import { CHART, ChartNote, SeriesChart } from '../components/charts';
import {
  Alert,
  Badge,
  Disclosure,
  EmptyState,
  Kpi,
  NumberInput,
  PageHeader,
  Panel,
  Segmented,
  SelectField,
  StatRow,
  TableWrap,
  TextField,
} from '../components/ui';

const EVENT_OPTIONS = FAILURE_EVENT_TYPES.map((e) => ({ value: e.type, label: e.label }));
const ALGORITHM_OPTIONS = ALGORITHMS.map((a) => ({ value: a.id, label: a.label }));

interface RunState extends SingleRunOutput {
  requestedAlgorithm: AlgorithmId;
}

const WEIGHT_FIELDS: { key: keyof typeof DEFAULT_OBJECTIVE_WEIGHTS; label: string; hint: string }[] = [
  { key: 'overflowCost', label: 'Overflow cost weight', hint: 'Penalty on normalised overflow spend.' },
  { key: 'deadlineViolations', label: 'Deadline violations weight', hint: 'Penalty per violated task fraction.' },
  { key: 'priorityDelay', label: 'Priority delay weight', hint: 'Penalty on priority-weighted waiting.' },
  { key: 'unusedCapacity', label: 'Unused capacity weight', hint: 'Penalty on expired prepaid share.' },
  { key: 'completionRate', label: 'Completion gap weight', hint: 'Penalty on uncompleted task share.' },
  { key: 'computationOverhead', label: 'Computation overhead weight', hint: 'Uses a deterministic candidate-count proxy.' },
];

function outcomeTone(o: TaskOutcome): 'good' | 'warn' | 'bad' | 'neutral' {
  if (o.status === 'completed') return o.onTime ? 'good' : 'warn';
  if (o.status === 'failed') return 'bad';
  return 'neutral';
}

export default function WorkloadScheduler() {
  const {
    scenarioId,
    config,
    customTasks,
    customTasksName,
    applyPreset,
    updateWorkload,
    updateExperiment,
    setCustomTasks,
    resetExperiment,
    toast,
  } = useExperiment();
  const single = useSimulationWorker();
  const fileRef = useRef<HTMLInputElement | null>(null);
  const [importErrors, setImportErrors] = useState<string[]>([]);
  const [algorithm, setAlgorithm] = useState<AlgorithmId>('edf');
  const [runSeedDraft, setRunSeedDraft] = useState<number | null>(null);
  const [run, setRun] = useState<RunState | null>(null);
  const [runError, setRunError] = useState<string | null>(null);
  const [tableView, setTableView] = useState<'schedule' | 'outcomes'>('schedule');
  const [outcomeFilter, setOutcomeFilter] = useState<'all' | 'completed' | 'failed' | 'deferred'>('all');

  const w = config.workload;
  const currency = w.currency;
  const periods = w.periods;
  const effectiveRunSeed = runSeedDraft ?? w.seed;

  const tasks = useMemo<Task[]>(() => customTasks ?? generateWorkload(config.workload), [customTasks, config.workload]);
  const summary = useMemo(() => summarizeWorkload(tasks, periods), [tasks, periods]);

  const presetOptions = [
    ...SCENARIO_PRESETS.map((p) => ({ value: p.id, label: p.name })),
    { value: 'custom', label: 'Custom (current settings)' },
  ];

  const togglePeak = (p: number) => {
    const set = new Set(w.peakPeriods);
    if (set.has(p)) set.delete(p);
    else set.add(p);
    updateWorkload({ peakPeriods: [...set].sort((a, b) => a - b) });
  };

  const handleImport = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = '';
    if (!file) return;
    if (file.size > MAX_IMPORT_BYTES) {
      setImportErrors([`“${file.name}” is ${(file.size / 1_000_000).toFixed(2)} MB; the import limit is ${(MAX_IMPORT_BYTES / 1_000_000).toFixed(0)} MB (${MAX_IMPORT_BYTES.toLocaleString('en-US')} bytes). Nothing was imported.`]);
      return;
    }
    try {
      const text = await file.text();
      const parsed = parseWorkloadFile(file.name, text, periods);
      if (!parsed.ok) {
        setImportErrors(parsed.errors.slice(0, 12));
        return;
      }
      setImportErrors([]);
      setCustomTasks(parsed.tasks, file.name);
      setRun(null);
      toast(`Imported ${parsed.tasks.length.toLocaleString('en-US')} tasks from ${file.name}. Generated workload is bypassed until cleared.`, 'success');
    } catch (err) {
      setImportErrors([`Could not read file: ${err instanceof Error ? err.message : String(err)}`]);
    }
  };

  const clearImport = () => {
    setCustomTasks(null);
    setImportErrors([]);
    setRun(null);
    toast('Imported tasks cleared; back to the deterministic generator.', 'info');
  };

  const addEvent = () => {
    const start = Math.min(1, Math.max(0, periods - 1));
    const end = Math.min(start + 1, periods - 1);
    const event: FailureEvent = { id: `evt-${Date.now()}`, type: 'capacity-reduction', startPeriod: start, endPeriod: end, magnitude: 0.2, label: '' };
    updateExperiment({ events: [...config.events, event] });
  };

  const updateEvent = (id: string, patch: Partial<FailureEvent>) => {
    updateExperiment({ events: config.events.map((e) => (e.id === id ? { ...e, ...patch } : e)) });
  };

  const removeEvent = (id: string) => {
    updateExperiment({ events: config.events.filter((e) => e.id !== id) });
  };

  const runSelected = async () => {
    setRunError(null);
    try {
      const out = await single.runSingleJob({
        algorithm,
        config: { ...config.workload, seed: effectiveRunSeed },
        customTasks,
        events: config.events,
        weights: config.weights,
      });
      setRun({ ...out, requestedAlgorithm: algorithm });
      setTableView('schedule');
      setOutcomeFilter('all');
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      if (message !== 'Run cancelled.') setRunError(message);
    }
  };

  const m = run?.result.metrics;
  const bucketData = useMemo(() => {
    if (!run) return [];
    return run.result.buckets.map((b) => ({
      label: b.label,
      capacity: b.prepaidAvailable,
      incoming: b.incomingDemand,
      prepaidUsed: b.prepaidUsed,
      overflow: b.overflowTokens,
      unused: b.unusedPrepaid,
      cumOverflowCost: b.cumulativeOverflowCost,
    }));
  }, [run]);

  const displayedOutcomes = useMemo(() => {
    if (!run?.result.taskOutcomes) return [];
    if (outcomeFilter === 'all') return run.result.taskOutcomes;
    return run.result.taskOutcomes.filter((o) => o.status === outcomeFilter);
  }, [run, outcomeFilter]);

  const modelNotes = run?.result.meta.notes ?? [];
  const selectedPreset = presetById(scenarioId);
  const generatedOnly = customTasks === null;

  return (
    <div className="fade-in">
      <PageHeader
        title="Workload Scheduler"
        description="Define the synthetic workload, inject deterministic failure events, optionally import your own task list, and run one scheduling algorithm with full bucket-level detail. Every algorithm shares the same time-bucketed prepaid-capacity model."
        actions={
          <>
            <select
              aria-label="Scenario preset"
              className="input w-auto max-w-[240px] cursor-pointer py-1.5 text-[12.5px]"
              value={SCENARIO_PRESETS.some((p) => p.id === scenarioId) ? scenarioId : 'custom'}
              onChange={(e) => applyPreset(e.target.value)}
            >
              {presetOptions.map((o) => (
                <option key={o.value} value={o.value}>
                  {o.label}
                </option>
              ))}
            </select>
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={() => {
                resetExperiment();
                setRun(null);
                setImportErrors([]);
                toast('Experiment reset to the standard preset.', 'info');
              }}
            >
              Reset experiment
            </button>
          </>
        }
      />

      {selectedPreset ? (
        <div className="mb-4">
          <Alert tone="info" title={`Preset: ${selectedPreset.name} — ${selectedPreset.tagline}`}>
            {selectedPreset.description}
          </Alert>
        </div>
      ) : null}

      <Panel
        title="Workload generator parameters"
        subtitle={generatedOnly ? 'Deterministic: the same configuration and seed always generate the identical task list.' : 'An imported task list is active. Generator settings below no longer decide the tasks, but buckets, capacity, failure rolls and prices still use these values.'}
        actions={<Badge tone={generatedOnly ? 'accent' : 'warn'}>{generatedOnly ? 'Simulated generator' : 'Imported tasks active'}</Badge>}
      >
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4">
          <TextField label="Experiment name" value={config.name} onChange={(v) => updateExperiment({ name: v })} maxLength={80} />
          <NumberInput label="Generator seed" value={w.seed} onChange={(v) => updateWorkload({ seed: v })} min={1} integer hint="Seeds workload generation and failure rolls" />
          <SelectField
            label="Task count"
            value={String(w.taskCount)}
            onChange={(v) => updateWorkload({ taskCount: Number(v) })}
            options={[
              ...TASK_COUNT_OPTIONS.map((n) => ({ value: String(n), label: n.toLocaleString('en-US') })),
              ...(TASK_COUNT_OPTIONS.includes(w.taskCount as (typeof TASK_COUNT_OPTIONS)[number]) ? [] : [{ value: String(w.taskCount), label: `${w.taskCount.toLocaleString('en-US')} (custom)` }]),
            ]}
            hint="100 to 10,000 tasks"
          />
          <NumberInput label="Time buckets" value={w.periods} onChange={(v) => updateWorkload({ periods: v })} min={1} max={48} integer hint="1–48 buckets in the horizon" />
          <NumberInput label="Hours per bucket" value={w.bucketHours} onChange={(v) => updateWorkload({ bucketHours: v })} min={0.25} max={24} step={0.25} suffix="h" hint="Display only; capacity expires per bucket" />
          <NumberInput label="Total prepaid capacity" value={w.totalCapacity} onChange={(v) => updateWorkload({ totalCapacity: v })} min={0} step={100000} suffix="tok" hint="Split across buckets by the distribution" />
          <SelectField label="Capacity distribution" value={w.capacityDistribution} onChange={(v) => updateWorkload({ capacityDistribution: v as CapacityDistribution })} options={CAPACITY_DISTRIBUTIONS.map((d) => ({ value: d, label: d }))} />
          <SelectField label="Arrival profile" value={w.arrivalProfile} onChange={(v) => updateWorkload({ arrivalProfile: v as ArrivalProfile })} options={ARRIVAL_PROFILES.map((d) => ({ value: d, label: d }))} />
          <NumberInput label="Fixed utilisation" value={w.fixedUtilisation} onChange={(v) => updateWorkload({ fixedUtilisation: v })} min={0} max={1} step={0.01} hint={`Fraction 0–1 reserved before scheduling (${formatPercent(w.fixedUtilisation)})`} />
          <NumberInput label="Urgent task ratio" value={w.urgentRatio} onChange={(v) => updateWorkload({ urgentRatio: v })} min={0} max={1} step={0.01} hint="Share of priority 4–5 tasks (non-flexible)" />
          <NumberInput label="Flexible task ratio" value={w.flexRatio} onChange={(v) => updateWorkload({ flexRatio: v })} min={0} max={1} step={0.01} hint="Share of non-urgent tasks that are flexible" />
          <NumberInput label="Base failure rate" value={w.failureRate} onChange={(v) => updateWorkload({ failureRate: v })} min={0} max={1} step={0.01} hint="Per-attempt probability, before failure events" />
          <NumberInput label="Retry limit" value={w.retryLimit} onChange={(v) => updateWorkload({ retryLimit: v })} min={0} max={10} integer hint="Max retries after a failed attempt" />
          <NumberInput
            label="Simulated validation rejection rate"
            value={w.validationFailureRate}
            onChange={(v) => updateWorkload({ validationFailureRate: v })}
            min={0}
            max={1}
            step={0.01}
            hint="Synthetic reliability roll on execution-successful outputs (0 = off). Not the deterministic JSON validator."
          />
          <NumberInput
            label="Validation retry limit"
            value={w.validationRetryLimit}
            onChange={(v) => updateWorkload({ validationRetryLimit: v })}
            min={0}
            max={10}
            integer
            hint="Max retries after a simulated rejection"
          />
          <NumberInput
            label="Validation retry backoff"
            value={w.validationRetryBackoff}
            onChange={(v) => updateWorkload({ validationRetryBackoff: v })}
            min={0}
            max={8}
            integer
            suffix="buckets"
            hint="Base backoff; delay doubles per rejection (cap 8)"
          />
          <NumberInput label="Min deadline (buckets)" value={w.minDeadlineBuckets} onChange={(v) => updateWorkload({ minDeadlineBuckets: v })} min={0} max={Math.max(0, periods - 1)} integer hint="Relative to arrival" />
          <NumberInput label="Max deadline (buckets)" value={w.maxDeadlineBuckets} onChange={(v) => updateWorkload({ maxDeadlineBuckets: v })} min={0} max={Math.max(0, periods - 1)} integer hint="Clamped inside the horizon" />
          <NumberInput label="Mean task tokens" value={w.meanTokens} onChange={(v) => updateWorkload({ meanTokens: v })} min={16} max={200000} step={100} suffix="tok" hint="Category multipliers apply" />
          <NumberInput label="Token spread (log σ)" value={w.tokenSpread} onChange={(v) => updateWorkload({ tokenSpread: v })} min={0} max={2} step={0.05} hint="Log-normal demand variation" />
          <NumberInput label="Overflow price" value={w.overflowPricePerMillion} onChange={(v) => updateWorkload({ overflowPricePerMillion: v })} min={0} step={0.5} suffix={`${currency}/M`} hint="Illustrative price for overflow tokens" />
          <NumberInput label="Prepaid fixed cost" value={w.prepaidFixedCost} onChange={(v) => updateWorkload({ prepaidFixedCost: v })} min={0} step={1} suffix={currency} hint="Charged once per run, identical for all algorithms" />
          <TextField label="Currency label" value={w.currency} onChange={(v) => updateWorkload({ currency: v })} maxLength={8} hint="Display label only (e.g. USD, EUR)" />
          <div className="sm:col-span-2 lg:col-span-3 xl:col-span-4">
            <div className="field-label">Peak periods (0-based bucket indices)</div>
            <div className="flex flex-wrap gap-1.5">
              {Array.from({ length: periods }, (_, i) => {
                const active = w.peakPeriods.includes(i);
                const disabled = w.capacityDistribution !== 'peak-weighted';
                return (
                  <button
                    key={i}
                    type="button"
                    disabled={disabled}
                    aria-pressed={active}
                    onClick={() => togglePeak(i)}
                    className={`cursor-pointer rounded-md border px-2 py-1 text-[11.5px] font-medium transition-colors disabled:cursor-not-allowed disabled:opacity-45 ${
                      active ? 'border-accent bg-accent text-white' : 'border-border bg-panel2 text-muted hover:border-borderstrong hover:text-text'
                    }`}
                  >
                    B{i}
                  </button>
                );
              })}
            </div>
            <p className="field-hint">
              {w.capacityDistribution === 'peak-weighted'
                ? 'Peak buckets receive 1.85× weight versus 0.85× for other buckets when capacity is allocated. Also useful with mid-peak arrivals.'
                : 'Peak selection only affects allocation when capacity distribution is “peak-weighted”.'}
            </p>
          </div>
        </div>
        <p className="mt-3 text-[11.5px] leading-relaxed text-faint">
          Total capacity {formatTokens(w.totalCapacity)} tokens over {periods} bucket{periods === 1 ? '' : 's'} × {w.bucketHours}h.{' '}
          {formatPercent(w.fixedUtilisation)} is reserved for fixed existing utilisation in every bucket, leaving{' '}
          {formatTokens(Math.max(0, Math.round(w.totalCapacity * (1 - w.fixedUtilisation))))} tokens available to the scheduler before failure events.
        </p>
      </Panel>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel
          title="Task population & import"
          subtitle="Preview of the exact task list the next run will use. Imported tasks are held in memory only and are never written to local storage."
          actions={
            <>
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => fileRef.current?.click()}>
                <FileUp size={13} /> Import CSV / JSON
              </button>
              {customTasks ? (
                <button type="button" className="btn btn-danger btn-sm" onClick={clearImport}>
                  <Trash2 size={13} /> Clear imported
                </button>
              ) : (
                <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadSampleCsv(periods)}>
                  <Download size={13} /> Sample CSV
                </button>
              )}
              <input ref={fileRef} type="file" accept=".csv,.json,text/csv,application/json" className="hidden" onChange={handleImport} aria-label="Import workload file" />
            </>
          }
        >
          {importErrors.length > 0 ? (
            <div className="mb-3">
              <Alert tone="error" title="Import rejected — no partial tasks were loaded">
                <ul className="mt-1 list-disc space-y-0.5 pl-4">
                  {importErrors.map((e, i) => (
                    <li key={i}>{e}</li>
                  ))}
                </ul>
              </Alert>
            </div>
          ) : null}
          <div className="mb-3 flex flex-wrap items-center gap-2">
            {customTasks ? (
              <Badge tone="warn">Imported: {customTasksName ?? 'tasks'} ({customTasks.length.toLocaleString('en-US')} tasks)</Badge>
            ) : (
              <Badge tone="accent">Generated deterministically · seed {w.seed}</Badge>
            )}
            <span className="text-[11.5px] text-faint">Columns: arrival,tokens,priority,deadline,flexible,category (optional failureProbability). Deadlines must fall inside buckets 0–{periods - 1}.</span>
          </div>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
            <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
              <div className="section-label">Tasks</div>
              <div className="tabular mt-0.5 text-[17px] font-semibold text-text">{summary.taskCount.toLocaleString('en-US')}</div>
            </div>
            <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
              <div className="section-label">Total demand</div>
              <div className="tabular mt-0.5 text-[17px] font-semibold text-text" title={`${summary.totalDemandTokens.toLocaleString('en-US')} tokens`}>
                {formatTokens(summary.totalDemandTokens)}
              </div>
            </div>
            <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
              <div className="section-label">Mean / median</div>
              <div className="tabular mt-0.5 text-[17px] font-semibold text-text">
                {formatTokens(summary.meanTokens)} <span className="text-[12px] font-normal text-muted">/ {formatTokens(summary.medianTokens)}</span>
              </div>
            </div>
            <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
              <div className="section-label">Urgent / flexible</div>
              <div className="tabular mt-0.5 text-[17px] font-semibold text-text">
                {formatPercent(summary.taskCount > 0 ? summary.urgentCount / summary.taskCount : null)}{' '}
                <span className="text-[12px] font-normal text-muted">/ {formatPercent(summary.taskCount > 0 ? summary.flexibleCount / summary.taskCount : null)}</span>
              </div>
            </div>
          </div>
          {tasks.length === 0 ? (
            <div className="mt-3">
              <EmptyState title="No tasks in the population" description="Set Task count above zero or import a CSV/JSON task file. With zero tasks every algorithm returns empty results rather than errors." />
            </div>
          ) : (
            <>
              <TableWrap maxHeight={330}>
                <table className="w-full border-collapse text-left">
                  <thead className="sticky top-0 bg-panel2">
                    <tr>
                      <th className="th">Task</th>
                      <th className="th text-right">Arrival</th>
                      <th className="th text-right">Deadline</th>
                      <th className="th text-right">Tokens</th>
                      <th className="th text-right">Priority</th>
                      <th className="th">Flexible</th>
                      <th className="th">Category</th>
                      <th className="th text-right">Fail p</th>
                    </tr>
                  </thead>
                  <tbody>
                    {tasks.slice(0, 80).map((t) => (
                      <tr key={t.id}>
                        <td className="td mono text-[11.5px]">{t.id}</td>
                        <td className="td tabular text-right">B{t.arrivalTime}</td>
                        <td className="td tabular text-right">B{t.deadline}</td>
                        <td className="td tabular text-right">{formatInt(t.tokens)}</td>
                        <td className="td tabular text-right">{t.priority}</td>
                        <td className="td text-[12px]">{t.flexible ? 'Yes' : 'No'}</td>
                        <td className="td text-[12px]">{t.category}</td>
                        <td className="td tabular text-right">{formatPercent(t.failureProbability)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </TableWrap>
              <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
                Showing {Math.min(80, tasks.length)} of {tasks.length.toLocaleString('en-US')} tasks. Arrival and deadline are 0-based bucket indices (out of {periods} buckets).{' '}
                {generatedOnly ? 'The same messages and arrival windows scale across task counts.' : 'Imported tasks stay fixed across benchmark seeds; only failure rolls vary.'} Demand-spike and temporary-failure events are applied at simulation time and are not shown in this preview.
              </p>
            </>
          )}
        </Panel>

        <div className="flex flex-col gap-4">
          <Panel
            title="Failure & disruption events"
            subtitle="Deterministic windows applied to the shared scenario before any algorithm runs. Windows and magnitudes are clamped to the horizon."
            actions={
              <button type="button" className="btn btn-secondary btn-sm" onClick={addEvent}>
                <Plus size={13} /> Add event
              </button>
            }
          >
            {config.events.length === 0 ? (
              <p className="rounded-lg border border-dashed border-borderstrong bg-panel2/50 px-3 py-4 text-center text-[12.5px] text-muted">
                No failure events. Add a capacity reduction, demand spike, temporary-failure window or resource exhaustion to stress-test the schedulers.
              </p>
            ) : (
              <div className="flex flex-col gap-3">
                {config.events.map((event, index) => (
                  <div key={event.id} className="rounded-lg border border-border bg-panel2 p-3">
                    <div className="mb-2 flex items-center justify-between gap-2">
                      <span className="section-label">Event {index + 1}</span>
                      <button type="button" className="btn btn-danger btn-sm" onClick={() => removeEvent(event.id)} aria-label={`Remove event ${index + 1}`}>
                        <X size={13} /> Remove
                      </button>
                    </div>
                    <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-12">
                      <div className="lg:col-span-4">
                        <SelectField label="Type" value={event.type} onChange={(v) => updateEvent(event.id, { type: v as FailureEventType })} options={EVENT_OPTIONS} />
                      </div>
                      <div className="lg:col-span-2">
                        <NumberInput label="Start bucket" value={event.startPeriod} onChange={(v) => updateEvent(event.id, { startPeriod: v })} min={0} max={Math.max(0, periods - 1)} integer />
                      </div>
                      <div className="lg:col-span-2">
                        <NumberInput label="End bucket" value={event.endPeriod} onChange={(v) => updateEvent(event.id, { endPeriod: v })} min={0} max={Math.max(0, periods - 1)} integer />
                      </div>
                      <div className="lg:col-span-2">
                        <NumberInput label="Magnitude" value={event.magnitude} onChange={(v) => updateEvent(event.id, { magnitude: v })} min={0} max={event.type === 'demand-spike' ? 3 : 1} step={0.05} hint={event.type === 'demand-spike' ? '0–3 (e.g. 0.8 = +80%)' : '0–1 fraction'} />
                      </div>
                      <div className="lg:col-span-2">
                        <TextField label="Label (optional)" value={event.label ?? ''} onChange={(v) => updateEvent(event.id, { label: v.slice(0, 80) })} placeholder="Outage window" />
                      </div>
                    </div>
                    <p className="mt-2 text-[11.5px] leading-snug text-muted">
                      {FAILURE_EVENT_TYPES.find((t) => t.type === event.type)?.hint}
                    </p>
                  </div>
                ))}
              </div>
            )}
            <p className="mt-3 text-[11.5px] leading-relaxed text-faint">
              Events are simulated interventions with exact deterministic effects: capacity reductions and exhaustion zero-out or shrink available prepaid tokens; demand spikes scale tokens of tasks arriving inside the window; temporary-failure windows raise per-attempt failure probability for attempts completing inside the window. They are not stochastic incident forecasts.
            </p>
          </Panel>

          <Panel title="Multi-objective weights" subtitle="Dimensionless preferences used by the multi-objective policy and its candidate local search." actions={<Badge tone="neutral">Lower objective is better</Badge>}>
            <Disclosure summary="Edit objective weights (defaults are illustrative)" defaultOpen={false}>
              <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
                {WEIGHT_FIELDS.map((f) => (
                  <NumberInput
                    key={f.key}
                    label={f.label}
                    value={config.weights[f.key]}
                    onChange={(v) => updateExperiment({ weights: { ...config.weights, [f.key]: v } })}
                    min={0}
                    max={100}
                    step={0.1}
                    hint={f.hint}
                  />
                ))}
              </div>
              <p className="mt-3 text-[11.5px] leading-relaxed text-faint">
                Weights change ranking and early-overflow decisions; they do not change measured costs. The objective normalises each component to roughly [0, 1] and computes a weighted sum (details in the Methodology page). The computation-overhead weight uses a deterministic candidate-count proxy, never wall-clock time, so results remain reproducible.
              </p>
            </Disclosure>
          </Panel>
        </div>
      </div>

      <Panel
        className="mt-4"
        title="Run one algorithm and inspect the schedule"
        subtitle="Single runs execute in a Web Worker with full details: every bucket, schedule entry and task outcome. Use the Benchmarks page to compare all six algorithms across seeds."
        actions={<Badge tone="cyan">Measured compute time</Badge>}
      >
        <div className="grid items-end gap-3 sm:grid-cols-[1fr_180px_auto_auto]">
          <SelectField label="Algorithm" value={algorithm} onChange={(v) => setAlgorithm(v as AlgorithmId)} options={ALGORITHM_OPTIONS} />
          <NumberInput label="Run seed" value={effectiveRunSeed} onChange={(v) => setRunSeedDraft(Math.max(1, Math.round(v)))} min={1} integer hint={runSeedDraft === null ? 'Defaults to generator seed' : 'Overrides seed for this run'} />
          <button type="button" className="btn btn-primary h-[34px]" onClick={runSelected} disabled={single.progress.running}>
            <Play size={14} /> {single.progress.running ? 'Running…' : 'Run selected algorithm'}
          </button>
          {runSeedDraft !== null ? (
            <button type="button" className="btn btn-secondary h-[34px]" onClick={() => setRunSeedDraft(null)}>
              Use generator seed
            </button>
          ) : (
            <span />
          )}
        </div>
        <p className="mt-2 text-[12px] leading-relaxed text-muted">{algorithmInfo(algorithm).description}</p>
        <p className="mt-1 text-[11.5px] text-faint">
          Complexity: {algorithmInfo(algorithm).complexity} · {run ? `Current result is for ${algorithmInfo(run.result.algorithm).label} (seed ${run.scenario.config.seed}).` : 'No run yet.'}
        </p>
        {single.progress.running ? (
          <p className="mt-2 text-[12px] text-accentstrong" role="status">
            Running {algorithmInfo(algorithm).label} for {tasks.length.toLocaleString('en-US')} tasks in a background worker…
            <button type="button" className="btn btn-danger btn-sm ml-2" onClick={single.reset}>Cancel simulation</button>
          </p>
        ) : null}
        {single.error || runError ? (
          <div className="mt-3">
            <Alert tone="error" title="Simulation failed">
              {single.error ?? runError}
            </Alert>
          </div>
        ) : null}

        {!run ? (
          <div className="mt-4">
            <EmptyState icon={<Eye size={24} />} title="No single-run result yet" description="Choose an algorithm and seed, then run it to see cost, overflow, unused prepaid capacity, failures, the bucket timeline and per-task outcomes." />
          </div>
        ) : (
          <div className="mt-4 flex flex-col gap-4">
            <div className="flex flex-wrap items-center gap-2">
              <Badge tone="accent">{run.result.label}</Badge>
              <Badge tone="neutral">Seed {run.scenario.config.seed}</Badge>
              <Badge tone="neutral">{run.scenario.tasks.length.toLocaleString('en-US')} tasks after spikes</Badge>
              <Badge tone="cyan">Measured compute {formatNumber(run.result.metrics.computeTimeMs, 2)} ms</Badge>
              <span className="text-[11.5px] text-faint">Objective total {formatNumber(run.result.objective.total, 4)} (lower is better) · candidates evaluated {run.result.meta.candidatesEvaluated}</span>
            </div>

            <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
              <Kpi label="Total estimated cost" value={formatMoney(m!.totalEstimatedCost, currency)} sub={`Fixed ${formatMoney(m!.prepaidFixedCost, currency, 2)} + overflow ${formatMoney(m!.overflowCost, currency, 4)}`} provenance="estimated" />
              <Kpi label="Overflow tokens" value={formatTokens(m!.overflowTokens)} sub={`${formatPercent(m!.consumedTokens ? m!.overflowTokens / m!.consumedTokens : null)} of consumed tokens · peak bucket ${formatTokens(m!.peakOverflowTokens)}`} provenance="simulated" />
              <Kpi label="Unused prepaid (expired)" value={formatTokens(m!.unusedPrepaid)} sub={m!.totalPrepaidAvailable ? `${formatPercent(1 - m!.capacityUtilization)} of available prepaid expired · utilisation ${formatPercent(m!.capacityUtilization)}` : 'No available prepaid capacity'} provenance="simulated" />
              <Kpi label="Completion rate" value={formatPercent(m!.completionRate)} sub={`${m!.completedTasks} completed · ${m!.permanentlyFailedTasks} failed · ${m!.deferredTasks} deferred`} provenance="simulated" tone={m!.completionRate >= 0.99 ? 'good' : 'default'} />
              <Kpi label="On-time compliance" value={formatPercent(m!.deadlineCompliance)} sub={`${m!.deadlineViolations} deadline violation${m!.deadlineViolations === 1 ? '' : 's'} · ${m!.onTimeCompleted} on time`} provenance="simulated" tone={m!.deadlineViolations === 0 ? 'good' : 'warn'} />
              <Kpi
                label="Mean waiting time"
                value={m!.meanWaitingBuckets === null ? 'N/A' : `${formatNumber(m!.meanWaitingBuckets, 2)} buckets`}
                sub={m!.meanWaitingHours === null ? 'No tasks' : `${formatNumber(m!.meanWaitingHours, 2)} hours (${formatNumber(w.bucketHours, 2)}h per bucket)`}
                provenance="simulated"
              />
            </div>

            <div className="grid gap-4 xl:grid-cols-3">
              <Panel className="xl:col-span-2" title="Bucket timeline" subtitle="Stacked bars: tokens scheduled from prepaid and overflow capacity. Lines: available prepaid capacity after events and incoming task demand at arrival.">
                <SeriesChart
                  data={bucketData}
                  xKey="label"
                  height={300}
                  valueFormatter={(v) => `${formatTokens(v)}`}
                  yFormatter={(v) => formatTokens(v)}
                  series={[
                    { key: 'prepaidUsed', label: 'Scheduled from prepaid', color: CHART.accent, kind: 'bar', stackId: 'sched' },
                    { key: 'overflow', label: 'Scheduled as overflow', color: CHART.bad, kind: 'bar', stackId: 'sched' },
                    { key: 'capacity', label: 'Available prepaid capacity', color: CHART.warn, kind: 'line' },
                    { key: 'incoming', label: 'Incoming demand (arrivals)', color: CHART.cyan, kind: 'line', strokeDasharray: '4 3' },
                  ]}
                />
                <ChartNote>
                  Prepaid capacity expires at the end of each bucket; it never carries over. Incoming demand counts tokens arriving in that bucket, while scheduled tokens include deferred work from earlier buckets. Unused prepaid is the gap between the prepaid bar and the capacity line.
                </ChartNote>
              </Panel>

              <div className="flex flex-col gap-4">
                <Panel title="Reliability & retries" subtitle="Failed attempts consume their tokens again on retry.">
                  <StatRow label="Total failed attempts" value={m!.totalFailures} />
                  <StatRow label="Tasks that ever failed" value={m!.failedTasksEver} />
                  <StatRow label="Recovered after retry" value={m!.recoveredTasks} />
                  <StatRow label="Permanently failed (retries exhausted)" value={m!.permanentlyFailedTasks} />
                  <StatRow label="Deferred beyond horizon" value={m!.deferredTasks} />
                  <StatRow label="Failure recovery rate" value={m!.failureRecoveryRate === null ? 'N/A (no task ever failed)' : formatPercent(m!.failureRecoveryRate)} />
                  <StatRow label="Retry tokens (overhead)" value={`${formatInt(m!.retryTokens)} (${formatPercent(m!.retryOverheadRatio)} of scheduled)`} />
                  <StatRow label="Extra overflow cost from failures" value={formatMoney(m!.failureAdditionalOverflowCost, currency)} />
                  <StatRow label="Simulated validation rejections" value={m!.validationMode ? m!.validationRejectionEvents : 'Off'} />
                  <StatRow label="Overflow on repeat attempts" value={formatMoney(m!.repeatAttemptExpenditure ?? null, currency)} hint="Included in total overflow cost." />
                </Panel>
                <Panel title="Multi-objective breakdown" subtitle={`Weighted total ${formatNumber(run.result.objective.total, 4)} · best candidate #${run.result.meta.bestCandidateIndex}`}>
                  {(['overflowCost', 'deadlineViolations', 'priorityDelay', 'unusedCapacity', 'completionGap', 'computationOverhead'] as const).map((key) => (
                    <StatRow key={key} label={`${key} (× weight)`} value={`${formatNumber(run.result.objective.components[key], 4)} → ${formatNumber(run.result.objective.weighted[key], 4)}`} />
                  ))}
                  {run.result.meta.localSearchImprovement > 0 ? <p className="mt-2 text-[11.5px] text-muted">Local search improvement over the base candidate: {formatNumber(run.result.meta.localSearchImprovement, 4)} objective points.</p> : null}
                  {modelNotes.length > 0 ? (
                    <ul className="mt-2 list-disc space-y-1 pl-4 text-[11.5px] leading-snug text-muted">
                      {modelNotes.map((n, i) => (
                        <li key={i}>{n}</li>
                      ))}
                    </ul>
                  ) : (
                    <p className="mt-2 text-[11.5px] leading-snug text-faint">The weighted objective is used for candidate selection by the multi-objective algorithm; it is reported for every algorithm so runs are comparable. It is not money.</p>
                  )}
                </Panel>
              </div>
            </div>

            <Panel
              title="Detailed execution trace"
              subtitle="Every schedule entry and task outcome is produced by the deterministic simulator for this seed. Tables show the first rows; the complete arrays exist in memory for this run."
              actions={
                <>
                  <Segmented
                    ariaLabel="Detail table"
                    value={tableView}
                    onChange={setTableView}
                    options={[
                      { value: 'schedule', label: `Schedule (${(run.result.schedule ?? []).length})` },
                      { value: 'outcomes', label: `Outcomes (${(run.result.taskOutcomes ?? []).length})` },
                    ]}
                  />
                  {tableView === 'outcomes' ? (
                    <select aria-label="Filter outcomes" className="input w-auto cursor-pointer py-1 text-[12px]" value={outcomeFilter} onChange={(e) => setOutcomeFilter(e.target.value as typeof outcomeFilter)}>
                      <option value="all">All statuses</option>
                      <option value="completed">Completed</option>
                      <option value="failed">Failed</option>
                      <option value="deferred">Deferred</option>
                    </select>
                  ) : null}
                </>
              }
            >
              {tableView === 'schedule' ? (
                (run.result.schedule ?? []).length === 0 ? (
                  <p className="text-[12.5px] text-muted">No tokens were scheduled (zero tasks, or every task failed before executing).</p>
                ) : (
                  <>
                    <TableWrap maxHeight={360}>
                      <table className="w-full border-collapse text-left">
                        <thead className="sticky top-0 bg-panel2">
                          <tr>
                            <th className="th">Bucket</th>
                            <th className="th">Task</th>
                            <th className="th text-right">Attempt</th>
                            <th className="th text-right">Tokens</th>
                            <th className="th text-right">Prepaid</th>
                            <th className="th text-right">Overflow</th>
                            <th className="th text-right">Priority</th>
                            <th className="th">Partial</th>
                          </tr>
                        </thead>
                        <tbody>
                          {(run.result.schedule ?? []).slice(0, 150).map((s, i) => (
                            <tr key={`${s.period}-${s.taskId}-${s.attempt}-${i}`}>
                              <td className="td tabular">B{s.period}</td>
                              <td className="td mono text-[11.5px]">{s.taskId}</td>
                              <td className="td tabular text-right">{s.attempt}</td>
                              <td className="td tabular text-right">{formatInt(s.tokens)}</td>
                              <td className="td tabular text-right">{formatInt(s.prepaidTokens)}</td>
                              <td className={`td tabular text-right ${s.overflowTokens > 0 ? 'text-bad' : ''}`}>{formatInt(s.overflowTokens)}</td>
                              <td className="td tabular text-right">{s.priority}</td>
                              <td className="td text-[12px]">{s.partial ? 'Yes' : 'No'}</td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </TableWrap>
                    <p className="mt-2 text-[11.5px] text-faint">
                      Showing {Math.min(150, (run.result.schedule ?? []).length)} of {(run.result.schedule ?? []).length} entries. Attempt 1 is the first try; higher attempt numbers are retries after failures. “Partial” marks an attempt that is not completed within the bucket and continues later.
                    </p>
                  </>
                )
              ) : displayedOutcomes.length === 0 ? (
                <p className="text-[12.5px] text-muted">No task outcomes match this filter.</p>
              ) : (
                <>
                  <TableWrap maxHeight={360}>
                    <table className="w-full border-collapse text-left">
                      <thead className="sticky top-0 bg-panel2">
                        <tr>
                          <th className="th">Task</th>
                          <th className="th">Status</th>
                          <th className="th">On time</th>
                          <th className="th text-right">Completed</th>
                          <th className="th text-right">Failed attempts</th>
                          <th className="th text-right">Consumed</th>
                          <th className="th text-right">Retry tokens</th>
                          <th className="th text-right">Wait (buckets)</th>
                          <th className="th text-right">Priority</th>
                          <th className="th text-right">Deadline</th>
                          <th className="th">Category</th>
                        </tr>
                      </thead>
                      <tbody>
                        {displayedOutcomes.slice(0, 150).map((o) => (
                          <tr key={o.id}>
                            <td className="td mono text-[11.5px]">{o.id}</td>
                            <td className="td">
                              <Badge tone={outcomeTone(o)}>
                                {o.status}
                                {o.status === 'completed' && !o.onTime ? ' late' : ''}
                              </Badge>
                            </td>
                            <td className={`td text-[12px] ${o.onTime ? 'text-good' : 'text-muted'}`}>{o.onTime ? 'Yes' : 'No'}</td>
                            <td className="td tabular text-right">{o.completedAt === null ? '—' : `B${o.completedAt}`}</td>
                            <td className="td tabular text-right">{o.failedAttempts}</td>
                            <td className="td tabular text-right">{formatInt(o.consumedTokens)}</td>
                            <td className="td tabular text-right">{formatInt(o.retryTokens)}</td>
                            <td className="td tabular text-right">{o.waitingBuckets === null ? 'N/A' : formatNumber(o.waitingBuckets, 2)}</td>
                            <td className="td tabular text-right">{o.priority}</td>
                            <td className="td tabular text-right">B{o.deadline}</td>
                            <td className="td text-[12px]">{o.category}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </TableWrap>
                  <p className="mt-2 text-[11.5px] text-faint">
                    Showing {Math.min(150, displayedOutcomes.length)} of {displayedOutcomes.length} outcome{displayedOutcomes.length === 1 ? '' : 's'}
                    {outcomeFilter === 'all' ? '' : ` (filtered to “${outcomeFilter}” from ${(run.result.taskOutcomes ?? []).length})`}. “N/A” waiting time means the task never started executing. Failed tasks exhausted the retry limit; deferred tasks still had retries left when the horizon ended.
                  </p>
                </>
              )}
            </Panel>
          </div>
        )}
      </Panel>
    </div>
  );
}

function downloadSampleCsv(periods: number): void {
  const maxDeadline = Math.max(0, periods - 1);
  const lines = [
    'arrival,tokens,priority,deadline,flexible,category,failureProbability',
    `0,1200,5,${Math.min(1, maxDeadline)},false,Document processing,0.05`,
    `0,800,2,${Math.min(3, maxDeadline)},true,Summarisation,0.1`,
    `${Math.min(1, maxDeadline)},450,3,${Math.min(4, maxDeadline)},false,Data extraction,0.02`,
    `${Math.min(2, maxDeadline)},1600,1,${maxDeadline},true,Batch analysis,0.05`,
  ];
  const blob = new Blob([lines.join('\r\n') + '\r\n'], { type: 'text/csv;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = 'tokenflux-sample-workload.csv';
  document.body.appendChild(a);
  a.click();
  a.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 1000);
}
