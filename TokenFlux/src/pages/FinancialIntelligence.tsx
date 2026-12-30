import { useMemo, useState } from 'react';
import { AlertTriangle, ArrowRight, Coins, Download, LineChart, Sparkles, TrendingDown } from 'lucide-react';
import { ALGORITHMS, type AlgorithmId } from '../engine/scheduler/model';
import {
  buildFinancialIntelligence,
  describeFinancialSummary,
  financialIntelligenceToCsv,
  type FinancialLineItem,
} from '../engine/sensitivity';
import { buildScenario } from '../engine/scenarioBuild';
import { formatMoney, formatMoneyFixed, formatNumber, formatPercent, formatSignedPercent, formatTokens } from '../engine/finance';
import { useExperiment } from '../store/ExperimentContext';
import { Badge, Kpi, NumberInput, PageHeader, Panel, SelectField, StatRow } from '../components/ui';
import { CHART, ChartNote, SeriesChart } from '../components/charts';
import { downloadTextFile } from '../lib/download';
import type { RouteId } from '../lib/useHashRoute';

function formatLineValue(item: FinancialLineItem, value: number | null, currency: string): string {
  if (value === null || !Number.isFinite(value)) return 'N/A';
  switch (item.unit) {
    case 'money':
      return formatMoney(value, currency, 4);
    case 'per-task':
      return `${formatMoney(value, currency, 6)} / completed task`;
    case 'per-million':
      return `${formatMoney(value, currency, 4)} / 1M tokens`;
    case 'percent':
      return formatPercent(value, 2);
    case 'ratio':
      return formatNumber(value, 4);
    case 'count':
      return formatNumber(value, 2);
  }
}

function formatLineDelta(item: FinancialLineItem, value: number | null, currency: string): string {
  if (value === null || !Number.isFinite(value)) return 'N/A';
  const sign = value > 0 ? '+' : '';
  if (item.unit === 'percent') return `${sign}${(value * 100).toFixed(2)} pp`;
  return `${sign}${formatLineValue(item, value, currency)}`;
}

export default function FinancialIntelligence({ onNavigate }: { onNavigate?: (route: RouteId) => void }) {
  const { config, customTasks, pricing, setPricing, promptStats, toast } = useExperiment();
  const [algorithm, setAlgorithm] = useState<AlgorithmId>('multi-objective');
  const [runsPerMonth, setRunsPerMonth] = useState(100);
  const [projectionEnabled, setProjectionEnabled] = useState(true);
  const [dimensionKey, setDimensionKey] = useState<string>('tokenDemand');

  const scenario = useMemo(
    () => buildScenario(config.workload, customTasks, config.events),
    [config.workload, config.events, customTasks],
  );

  const fin = useMemo(
    () =>
      buildFinancialIntelligence({
        scenario,
        algorithm,
        weights: config.weights,
        pricing,
        promptStats: promptStats ? { originalTokens: promptStats.originalTokens, optimisedTokens: promptStats.optimisedTokens, reductionFraction: promptStats.reductionFraction } : null,
        runsPerMonth: projectionEnabled && runsPerMonth > 0 ? runsPerMonth : null,
      }),
    [scenario, algorithm, config.weights, pricing, promptStats, projectionEnabled, runsPerMonth],
  );

  const currency = fin.currency;
  const savings = fin.savings;
  const base = fin.baseline;
  const opt = fin.optimised;
  const negative = savings.negative;

  const dim = fin.sensitivity.find((d) => d.key === dimensionKey) ?? fin.sensitivity[0];
  const dimChartData = dim
    ? dim.points.map((p) => ({
        label: p.label,
        baselineCost: p.baselineCost,
        optimisedCost: p.optimisedCost,
        totalSavings: p.totalSavings,
      }))
    : [];

  const exportCsv = () => {
    downloadTextFile(`tokenflux-financial-intelligence-${algorithm}.csv`, financialIntelligenceToCsv(fin), 'text/csv;charset=utf-8');
    toast('Financial intelligence CSV downloaded (illustrative estimates).', 'success');
  };

  return (
    <div className="fade-in">
      <PageHeader
        title="Financial Intelligence"
        badge={<Badge tone="warn">Illustrative estimates</Badge>}
        description="Explore how user-editable illustrative prices turn simulated token flows into estimated expenditure. Fixed prepaid fees and overflow expenditure are shown separately from prompt-layer input costs, and savings are never combined across layers."
        actions={
          <>
            <button type="button" className="btn btn-secondary btn-sm" onClick={exportCsv}>
              <Download size={13} /> Export CSV
            </button>
            <button type="button" className="btn btn-ghost btn-sm" onClick={() => onNavigate?.('settings')}>
              Full pricing settings <ArrowRight size={13} />
            </button>
          </>
        }
      />

      <div className="mb-4 grid gap-4 xl:grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)]">
        <Panel
          title="Editable illustrative pricing assumptions"
          subtitle="These are assumptions, not provider quotes or fetched prices. All figures below recompute immediately with full precision (no intermediate rounding)."
        >
          <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
            <div className="min-w-0">
              <label htmlFor="fin-currency" className="field-label">
                Currency code
              </label>
              <input
                id="fin-currency"
                className="input uppercase"
                value={pricing.currency}
                maxLength={8}
                onChange={(e) => setPricing({ currency: e.target.value })}
                placeholder="USD"
              />
            </div>
            <NumberInput label="Input price / 1M tokens" value={pricing.inputPricePerMillion} min={0} max={1_000_000} step={0.25} suffix={`${currency}/1M`} onChange={(v) => setPricing({ inputPricePerMillion: v })} hint="Prompt-layer input price only." />
            <NumberInput label="Output price / 1M tokens" value={pricing.outputPricePerMillion} min={0} max={1_000_000} step={1} suffix={`${currency}/1M`} onChange={(v) => setPricing({ outputPricePerMillion: v })} hint="Kept as an assumption; output tokens are not modelled (N/A)." />
            <NumberInput label="Overflow price / 1M tokens" value={pricing.overflowPricePerMillion} min={0} max={1_000_000} step={0.5} suffix={`${currency}/1M`} onChange={(v) => setPricing({ overflowPricePerMillion: v })} hint="Reprices overflow tokens for both FCFS and the candidate." />
            <NumberInput label="Fixed prepaid cost" value={pricing.prepaidFixedCost} min={0} max={1_000_000} step={1} suffix={currency} onChange={(v) => setPricing({ prepaidFixedCost: v })} hint="Paid once per run; identical for both algorithms." />
            <div className="min-w-0">
              <NumberInput label="Estimated runs / month" value={runsPerMonth} min={0} max={100_000} step={10} integer onChange={(v) => setRunsPerMonth(v)} disabled={!projectionEnabled} hint="Used only for the optional linear projection below." />
              <label className="mt-2 flex cursor-pointer items-center gap-2 text-[12px] text-muted">
                <input type="checkbox" className="accent-[var(--accent)]" checked={projectionEnabled} onChange={(e) => setProjectionEnabled(e.target.checked)} />
                Show monthly projection
              </label>
            </div>
          </div>
          <p className="mt-3 text-[11.5px] leading-relaxed text-faint">
            Scenario inputs: {config.name} · {scenario.tasks.length.toLocaleString('en-US')} tasks · {scenario.buckets.length} buckets · seed {config.workload.seed} ·{' '}
            {customTasks ? 'imported task list' : 'generated synthetic workload'}. {fin.pricingDisclaimer}
          </p>
        </Panel>

        <Panel title="Candidate policy and summary" subtitle="FCFS baseline versus the selected policy on the identical simulated scenario.">
          <div className="flex flex-wrap items-end gap-3">
            <div className="w-[min(260px,100%)]">
              <SelectField
                label="Candidate algorithm"
                value={algorithm}
                onChange={(v) => setAlgorithm(v as AlgorithmId)}
                options={ALGORITHMS.map((a) => ({ value: a.id, label: a.label }))}
              />
            </div>
            <div className="pb-1.5 text-[12px] text-muted">{fin.baselineAlgorithm.toUpperCase()} → {algorithm}</div>
          </div>
          <div className="mt-3 rounded-lg border border-border bg-panel2 p-3 text-[12.5px] leading-relaxed text-text">
            <div className="flex items-start gap-2">
              {negative ? <TrendingDown size={15} className="mt-0.5 shrink-0 text-bad" /> : <Coins size={15} className="mt-0.5 shrink-0 text-accentstrong" />}
              <p>{describeFinancialSummary(fin)}</p>
            </div>
            {!fin.fairness.comparableService ? (
              <div className="mt-3 flex items-start gap-2 rounded-lg border border-warn/40 bg-warn/8 p-3 text-[12px] leading-relaxed text-text" role="status">
                <AlertTriangle size={15} className="mt-0.5 shrink-0 text-warn" />
                <div>
                  <p className="font-semibold">Comparable-service warning: raw saving is not like-for-like</p>
                  <p className="mt-0.5">{fin.fairness.headline} {fin.fairness.note}</p>
                </div>
              </div>
            ) : (
              <p className="mt-2 text-[11.5px] leading-relaxed text-muted">{fin.fairness.headline}</p>
            )}
            {negative ? (
              <p className="mt-2 flex items-start gap-1.5 text-[12px] text-bad">
                <AlertTriangle size={14} className="mt-0.5 shrink-0" /> Negative saving: the candidate’s estimated expenditure exceeds FCFS here. The loss is shown
                unclamped and is not hidden behind service-quality metrics.
              </p>
            ) : null}
            {savings.absolute !== null && Math.abs(savings.absolute) <= 1e-12 ? (
              <p className="mt-2 text-[11.5px] text-faint">No estimated expenditure difference versus FCFS on these inputs.</p>
            ) : null}
          </div>
          <div className="mt-3 grid gap-2 sm:grid-cols-2">
            <StatRow label="Prepaid fixed cost (both runs)" value={formatMoneyFixed(base.prepaidFixedCost, currency, 2)} />
            <StatRow label="Overflow price used" value={`${formatMoneyFixed(pricing.overflowPricePerMillion, currency, 2)} / 1M tokens`} />
            <StatRow label="Cost per completed task" value={base.costPerCompletedTask === null ? 'N/A' : `${formatMoney(base.costPerCompletedTask, currency, 6)} → ${opt.costPerCompletedTask === null ? 'N/A' : formatMoney(opt.costPerCompletedTask, currency, 6)}`} hint="N/A when zero tasks completed." />
            <StatRow label="Tasks completed (baseline → candidate)" value={`${base.completedTasks.toLocaleString('en-US')} → ${opt.completedTasks.toLocaleString('en-US')}`} hint="Raw cost savings are only like-for-like when both runs complete the same number of tasks." />
            <StatRow label="Cost per 1M tokens processed" value={base.costPerMillionTokensProcessed === null ? 'N/A' : `${formatMoney(base.costPerMillionTokensProcessed, currency, 4)} → ${opt.costPerMillionTokensProcessed === null ? 'N/A' : formatMoney(opt.costPerMillionTokensProcessed, currency, 4)}`} hint="N/A when zero tokens processed." />
            <StatRow
              label="Validated outputs (baseline → candidate)"
              value={`${base.validatedOutputs.toLocaleString('en-US')} → ${opt.validatedOutputs.toLocaleString('en-US')}`}
              hint={base.validationMode || opt.validationMode ? 'Simulated validation retry mode active.' : 'Validation simulation off: validated outputs equal completed tasks.'}
            />
          </div>
        </Panel>
      </div>

      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi
          label="Baseline / FCFS estimated cost"
          value={formatMoney(base.totalEstimatedCost, currency)}
          sub={`Fixed ${formatMoney(base.prepaidFixedCost, currency, 2)} + overflow ${formatMoney(base.overflowCost, currency, 2)}`}
          provenance="estimated"
        />
        <Kpi
          label="Optimised estimated cost"
          value={formatMoney(opt.totalEstimatedCost, currency)}
          sub={`Fixed ${formatMoney(opt.prepaidFixedCost, currency, 2)} + overflow ${formatMoney(opt.overflowCost, currency, 2)} · ${algorithm}`}
          provenance="estimated"
        />
        <Kpi
          label="FCFS spend minus candidate"
          value={`${negative ? '−' : ''}${formatMoney(Math.abs(savings.absolute ?? 0), currency)}`}
          sub={`${formatSignedPercent(savings.relative)} vs FCFS${savings.relative === null ? ' (baseline cost is zero)' : ''} · modelled, not realised cash`}
          tone={!fin.fairness.comparableService ? 'warn' : negative ? 'bad' : 'default'}
          provenance="estimated"
        />
        <Kpi
          label="Prepaid capacity utilisation"
          value={`${formatPercent(base.capacityUtilization)} → ${formatPercent(opt.capacityUtilization)}`}
          sub={`${((opt.capacityUtilization - base.capacityUtilization) * 100 >= 0 ? '+' : '') + ((opt.capacityUtilization - base.capacityUtilization) * 100).toFixed(2)} pp · allocation metric, not cash`}
          provenance="simulated"
        />
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]">
        <Panel
          title="Expenditure breakdown"
          subtitle="Line items are computed from unrounded values and formatted only for display. Higher-is-better vs lower-is-better is stated per line."
        >
          <div className="overflow-x-auto rounded-lg border border-border">
            <table className="w-full min-w-[640px] border-collapse text-left">
              <thead>
                <tr>
                  <th className="th">Line item</th>
                  <th className="th text-right">FCFS baseline</th>
                  <th className="th text-right">Optimised</th>
                  <th className="th text-right">Difference</th>
                </tr>
              </thead>
              <tbody>
                {fin.lineItems.map((item) => (
                  <tr key={item.key}>
                    <td className="td">
                      <div className="font-medium">{item.label}</div>
                      <div className="mt-0.5 text-[11px] leading-snug text-faint">{item.note}</div>
                    </td>
                    <td className="td tabular text-right">{formatLineValue(item, item.baseline, currency)}</td>
                    <td className="td tabular text-right">{formatLineValue(item, item.optimised, currency)}</td>
                    <td className={`td tabular text-right ${item.difference !== null && item.difference < -1e-12 ? 'text-good' : item.difference !== null && item.difference > 1e-12 ? 'text-warn' : ''}`}>
                      {formatLineDelta(item, item.difference, currency)}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="mt-3 flex list-disc flex-col gap-1 pl-4 text-[11.5px] leading-relaxed text-faint">
            {fin.notes.slice(0, 4).map((n, i) => (
              <li key={i}>{n}</li>
            ))}
          </ul>
        </Panel>

        <div className="flex flex-col gap-4">
          <Panel
            title="Prompt-layer cost (separate, never combined)"
            subtitle="Input-side prompt cost uses the measured local token counts and the editable input price. Output tokens are not modelled."
            actions={promptStats ? <Badge tone="cyan">Measured tokens</Badge> : undefined}
          >
            {fin.prompt.included ? (
              <>
                <div className="grid gap-2 sm:grid-cols-2">
                  <StatRow label="Measured tokens" value={`${formatTokens(fin.prompt.originalTokens)} → ${formatTokens(fin.prompt.optimisedTokens)}`} hint={`${formatPercent(fin.prompt.reductionFraction)} reduction · ${promptStats?.encoding}`} />
                  <StatRow label="Prompt input cost" value={`${formatMoney(fin.prompt.originalInputCost, currency, 6)} → ${formatMoney(fin.prompt.optimisedInputCost, currency, 6)}`} hint="Original → optimised, input price only." />
                  <StatRow label="Prompt input saving" value={formatMoney(fin.prompt.inputSavings, currency, 6)} hint="Illustrative; not added to scheduling savings." />
                  <StatRow label="Output expenditure" value="N/A" hint="Output tokens not modelled." />
                </div>
                <p className="mt-3 rounded-lg border border-border bg-panel2 px-3 py-2 text-[11.5px] leading-relaxed text-muted">{fin.prompt.note}</p>
              </>
            ) : (
              <div className="text-[12.5px] leading-relaxed text-muted">
                <p>No prompt statistics yet. Run a prompt through the Token Optimiser to see measured token counts and illustrative input-cost differences here.</p>
                <button type="button" className="btn btn-secondary btn-sm mt-2.5" onClick={() => onNavigate?.('optimiser')}>
                  <Sparkles size={13} /> Open Token Optimiser
                </button>
              </div>
            )}
          </Panel>

          <Panel title="Monthly projection (optional estimate)" subtitle="Linear scaling of one simulated run using your run-count assumption — not a forecast.">
            {fin.monthlyProjection ? (
              <>
                <div className="grid gap-2 sm:grid-cols-2">
                  <StatRow label="Runs per month" value={formatNumber(fin.monthlyProjection.runsPerMonth, 0)} />
                  <StatRow label="Monthly baseline cost" value={formatMoney(fin.monthlyProjection.baselineCost, currency, 2)} />
                  <StatRow label="Monthly optimised cost" value={formatMoney(fin.monthlyProjection.optimisedCost, currency, 2)} />
                  <StatRow label="Monthly raw spend difference" value={`${fin.monthlyProjection.savings < 0 ? '−' : ''}${formatMoney(Math.abs(fin.monthlyProjection.savings), currency, 2)}`} hint={fin.monthlyProjection.relativeSavings === null ? 'N/A (zero baseline)' : `${formatSignedPercent(fin.monthlyProjection.relativeSavings)} vs baseline`} />
                  <StatRow label="Annual raw spend difference" value={formatMoney(fin.monthlyProjection.annualisedSavings, currency, 2)} />
                  <StatRow label="Annualised baseline" value={formatMoney(fin.monthlyProjection.annualisedBaseline, currency, 2)} />
                  <StatRow label="Annualised optimised" value={formatMoney(fin.monthlyProjection.annualisedOptimised, currency, 2)} />
                </div>
                <p className="mt-2 text-[11.5px] leading-relaxed text-faint">{fin.monthlyProjection.note}</p>
              </>
            ) : (
              <p className="text-[12.5px] text-muted">Enable the monthly projection and enter runs per month above to see a linear estimate.</p>
            )}
          </Panel>
        </div>
      </div>

      <div className="mt-4">
        <Panel
          title="Break-even reference points"
          subtitle="Derived from the modelled run pair; illustrative arithmetic, not a forecast of adoption cost or production savings. The same overflow price and fixed prepaid fee apply to both runs."
          actions={<Badge tone="warn">Illustrative</Badge>}
        >
          <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-4">
            <StatRow
              label="Monthly outlay break-even"
              value={fin.breakEven.monthlyOutlay === null ? 'N/A — no positive monthly saving' : formatMoney(fin.breakEven.monthlyOutlay, currency, 4)}
              hint="Additional candidate-specific monthly cost that would fully consume the modelled monthly saving."
            />
            <StatRow
              label="Annual outlay break-even"
              value={fin.breakEven.annualOutlay === null ? 'N/A' : formatMoney(fin.breakEven.annualOutlay, currency, 4)}
              hint="Twelve times the monthly break-even outlay."
            />
            <StatRow
              label="Completed tasks at candidate cost for unit-cost parity"
              value={fin.breakEven.tasksForUnitCostParity === null ? 'N/A' : formatNumber(fin.breakEven.tasksForUnitCostParity, 2)}
              hint={`Candidate total cost ÷ FCFS cost per completed task. FCFS completed ${base.completedTasks.toLocaleString('en-US')}.`}
            />
            <StatRow
              label="Validated outputs for unit-cost parity"
              value={fin.breakEven.validatedOutputsForUnitCostParity === null ? 'N/A' : formatNumber(fin.breakEven.validatedOutputsForUnitCostParity, 2)}
              hint={`Candidate total cost ÷ FCFS cost per validated output. FCFS validated ${base.validatedOutputs.toLocaleString('en-US')}.`}
            />
          </div>
          <p className="mt-3 rounded-lg border border-border bg-panel2 px-3 py-2 text-[11.5px] leading-relaxed text-muted">{fin.breakEven.note}</p>
          {!fin.fairness.comparableService && fin.fairness.comparableServiceSaving !== null ? (
            <div className="mt-3 grid gap-2 sm:grid-cols-2">
              <StatRow
                label="Volume-normalised cost (assumption)"
                value={formatMoney(fin.fairness.comparableServiceCost, currency, 6)}
                hint="Candidate average cost per completed task × baseline completed tasks."
              />
              <StatRow
                label="Volume-normalised difference (assumption)"
                value={formatMoney(fin.fairness.comparableServiceSaving, currency, 6)}
                hint="Baseline total cost minus comparable-service cost. Not a guarantee: assumes the candidate's average unit cost holds at baseline volume."
              />
            </div>
          ) : null}
        </Panel>
      </div>

      <div className="mt-4">
        <Panel
          title="Sensitivity analysis"
          subtitle="Each dimension regenerates a synthetic workload from the same seed with ONE assumption changed, and runs FCFS vs the candidate with identical seeds, events, weights and pricing. Imported task lists are replaced by generated workloads for sensitivity only."
          actions={
            <select aria-label="Sensitivity dimension" className="input w-auto cursor-pointer py-1 text-[12px]" value={dimensionKey} onChange={(e) => setDimensionKey(e.target.value)}>
              {fin.sensitivity.map((d) => (
                <option key={d.key} value={d.key}>
                  {d.label}
                </option>
              ))}
            </select>
          }
        >
          {dim ? (
            <>
              <p className="mb-3 text-[12.5px] leading-relaxed text-muted">{dim.description}</p>
              <div className="grid gap-4 xl:grid-cols-2">
                <div>
                  <SeriesChart
                    data={dimChartData}
                    xKey="label"
                    height={260}
                    yFormatter={(v) => `${currency} ${v >= 1000 ? `${(v / 1000).toFixed(1)}K` : v.toFixed(2)}`}
                    valueFormatter={(v) => formatMoney(v, currency, 4)}
                    series={[
                      { key: 'baselineCost', label: 'FCFS estimated cost', color: CHART.muted, kind: 'bar' },
                      { key: 'optimisedCost', label: 'Candidate estimated cost', color: CHART.accent, kind: 'bar' },
                    ]}
                  />
                  <ChartNote>
                    Costs use the editable pricing on this page. Savings range for this dimension: {formatMoney(dim.worstSavings, currency)} to {formatMoney(dim.bestSavings, currency)}
                    {dim.nonMonotonicOrNegative ? ' — non-monotonic or negative at one or more points.' : '.'}
                  </ChartNote>
                </div>
                <div className="overflow-x-auto rounded-lg border border-border">
                  <table className="w-full min-w-[520px] border-collapse text-left">
                    <thead>
                      <tr>
                        <th className="th">Assumption point</th>
                        <th className="th text-right">FCFS cost</th>
                        <th className="th text-right">Optimised cost</th>
                        <th className="th text-right">Saving</th>
                        <th className="th text-right">Relative</th>
                        <th className="th text-right">Completion Δ</th>
                      </tr>
                    </thead>
                    <tbody>
                      {dim.points.map((p) => (
                        <tr key={p.label}>
                          <td className="td">
                            <div className="text-[12px] font-medium">{p.label}</div>
                            <div className="text-[10.5px] text-faint">{p.description}</div>
                          </td>
                          <td className="td tabular text-right">{formatMoney(p.baselineCost, currency, 4)}</td>
                          <td className="td tabular text-right">{formatMoney(p.optimisedCost, currency, 4)}</td>
                          <td className={`td tabular text-right ${p.negativeSavings ? 'font-semibold text-bad' : p.totalSavings > 1e-12 ? 'text-good' : ''}`}>
                            {formatMoney(p.totalSavings, currency, 4)}
                            {p.negativeSavings ? ' (negative)' : ''}
                          </td>
                          <td className="td tabular text-right">{formatSignedPercent(p.relativeSavings)}</td>
                          <td className="td tabular text-right">{`${(p.optimisedCompletionRate - p.baselineCompletionRate) * 100 >= 0 ? '+' : ''}${((p.optimisedCompletionRate - p.baselineCompletionRate) * 100).toFixed(2)} pp`}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
              <div className="mt-3 flex flex-wrap gap-1.5">
                {fin.sensitivity.map((d) => (
                  <button
                    key={d.key}
                    type="button"
                    onClick={() => setDimensionKey(d.key)}
                    className={`badge cursor-pointer ${d.key === dim.key ? 'border-accent bg-accentsoft text-accentstrong' : 'border-borderstrong bg-panel2 text-muted hover:text-text'}`}
                    aria-pressed={d.key === dim.key}
                  >
                    {d.label} · {formatMoney(d.bestSavings, currency)} best
                    {d.nonMonotonicOrNegative ? ' ⚠' : ''}
                  </button>
                ))}
              </div>
            </>
          ) : null}
          <div className="mt-3 flex items-start gap-2 rounded-lg border border-warn/35 bg-warn/8 px-3 py-2 text-[11.5px] leading-relaxed text-muted">
            <LineChart size={14} className="mt-0.5 shrink-0 text-warn" />
            <span>
              Sensitivity results are conditional on the one-at-a-time assumption change and the deterministic seed. They are not confidence intervals, scenario
              probabilities or forecasts. {fin.notes[5]}
            </span>
          </div>
        </Panel>
      </div>
    </div>
  );
}
