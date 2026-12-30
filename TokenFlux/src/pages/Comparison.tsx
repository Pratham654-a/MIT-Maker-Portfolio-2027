import { useMemo, useState } from 'react';
import { AlertTriangle, ArrowDownRight, ArrowUpRight, CheckCircle2, Download, FileText, Minus } from 'lucide-react';
import { ALGORITHMS, type AlgorithmId } from '../engine/scheduler/model';
import {
  buildComparisonReport,
  comparisonToCsv,
  comparisonToText,
  formatComparisonDelta,
  formatComparisonValue,
} from '../engine/comparison';
import { buildScenario } from '../engine/scenarioBuild';
import { formatMoney, formatPercent, formatSignedPercent, formatTokens } from '../engine/finance';
import { useExperiment } from '../store/ExperimentContext';
import { Badge, Kpi, PageHeader, Panel, StatRow } from '../components/ui';
import { CHART, ChartNote, SeriesChart } from '../components/charts';
import { downloadTextFile } from '../lib/download';
import type { RouteId } from '../lib/useHashRoute';

export default function Comparison({ onNavigate }: { onNavigate?: (route: RouteId) => void }) {
  const { config, customTasks, benchmark, toast } = useExperiment();
  const [algorithm, setAlgorithm] = useState<AlgorithmId>('multi-objective');

  const scenario = useMemo(
    () => buildScenario(config.workload, customTasks, config.events),
    [config.workload, config.events, customTasks],
  );

  const report = useMemo(
    () =>
      buildComparisonReport({
        scenario,
        algorithm,
        weights: config.weights,
        scenarioName: config.name,
        seed: config.workload.seed,
        taskSource: customTasks ? 'imported' : 'generated',
      }),
    [scenario, algorithm, config.weights, config.name, config.workload.seed, customTasks],
  );

  const currency = report.currency;
  const savings = report.savings;
  const verdictTone =
    report.overallVerdict === 'improved'
      ? 'border-good/40 bg-good/10 text-good'
      : report.overallVerdict === 'worsened'
        ? 'border-bad/40 bg-bad/10 text-bad'
        : report.overallVerdict === 'mixed'
          ? 'border-warn/40 bg-warn/10 text-warn'
          : 'border-borderstrong bg-panel2 text-muted';

  const chartData = report.buckets.map((b) => ({
    label: b.label,
    baseOverflow: b.baselineOverflow,
    optOverflow: b.optimisedOverflow,
    baseUnused: b.baselineUnused,
    optUnused: b.optimisedUnused,
    baseCumulativeCost: b.baselineCumulativeCost,
    optCumulativeCost: b.optimisedCumulativeCost,
  }));

  const exportCsv = () => {
    downloadTextFile(`tokenflux-comparison-fcfs-vs-${algorithm}.csv`, comparisonToCsv(report), 'text/csv;charset=utf-8');
    toast('Comparison CSV downloaded (no prompt text).', 'success');
  };
  const exportText = () => {
    downloadTextFile(`tokenflux-comparison-fcfs-vs-${algorithm}.txt`, comparisonToText(report), 'text/plain;charset=utf-8');
    toast('Comparison report downloaded.', 'success');
  };
  const exportJson = () => {
    downloadTextFile(`tokenflux-comparison-fcfs-vs-${algorithm}.json`, JSON.stringify(report, null, 2), 'application/json;charset=utf-8');
    toast('Comparison JSON downloaded.', 'success');
  };

  return (
    <div className="fade-in">
      <PageHeader
        title="Before/After Comparison"
        badge={<Badge tone="cyan">Identical inputs</Badge>}
        description="Compare the FCFS baseline against one candidate policy on the exact same prepared workload, capacity profile, seeds, deadlines, failures, prices and horizon. Absolute differences, relative changes, trade-offs and negative savings are shown without clamping."
        actions={
          <>
            <button type="button" className="btn btn-secondary btn-sm" onClick={exportCsv}>
              <Download size={13} /> CSV
            </button>
            <button type="button" className="btn btn-secondary btn-sm" onClick={exportText}>
              <FileText size={13} /> Report
            </button>
            <button type="button" className="btn btn-secondary btn-sm" onClick={exportJson}>
              <Download size={13} /> JSON
            </button>
          </>
        }
      />

      <div className="card mb-4 flex flex-wrap items-center gap-3 p-4">
        <label className="field-label !mb-0" htmlFor="comparison-algorithm">
          Candidate policy (baseline is always FCFS)
        </label>
        <select
          id="comparison-algorithm"
          className="input w-auto min-w-[220px] cursor-pointer py-1 text-[12.5px]"
          value={algorithm}
          onChange={(e) => setAlgorithm(e.target.value as AlgorithmId)}
        >
          {ALGORITHMS.map((a) => (
            <option key={a.id} value={a.id}>
              {a.label}
            </option>
          ))}
        </select>
        <span className="text-[12px] text-muted">
          {config.name} · {scenario.tasks.length.toLocaleString('en-US')} tasks · {scenario.buckets.length} buckets · seed {config.workload.seed} · {currency}
        </span>
        {benchmark ? (
          <button type="button" className="btn btn-ghost btn-sm ml-auto" onClick={() => onNavigate?.('benchmarks')}>
            Open multi-seed benchmarks
          </button>
        ) : null}
      </div>

      <div className={`mb-4 flex flex-wrap items-start gap-3 rounded-xl border p-4 ${verdictTone}`} role="status">
        {report.overallVerdict === 'improved' ? (
          <CheckCircle2 size={18} className="mt-0.5 shrink-0" />
        ) : report.overallVerdict === 'mixed' ? (
          <AlertTriangle size={18} className="mt-0.5 shrink-0" />
        ) : report.overallVerdict === 'worsened' ? (
          <AlertTriangle size={18} className="mt-0.5 shrink-0" />
        ) : (
          <Minus size={18} className="mt-0.5 shrink-0" />
        )}
        <div className="min-w-0 flex-1">
          <div className="text-[13px] font-semibold">
            Verdict: {report.overallVerdict.toUpperCase()} — {report.baselineLabel} vs {report.optimisedLabel}
          </div>
          <p className="mt-0.5 text-[12px] leading-relaxed">
            Total estimated cost {formatMoney(savings.baselineCost, currency)} → {formatMoney(savings.optimisedCost, currency)} · raw spend difference{' '}
            <span className="tabular font-semibold">{formatMoney(savings.totalCostSavings, currency)}</span> ({formatSignedPercent(savings.relativeSavings)}).
            {savings.negativeSavings
              ? ' Negative saving: the candidate costs more than FCFS on this scenario. It is reported as-is, not hidden or clamped.'
              : savings.totalCostSavings !== null && savings.totalCostSavings <= 1e-12
                ? ' No estimated cost improvement versus FCFS on these inputs.'
                : ' Saving is avoided modelled overflow expenditure, not realised cash.'}
          </p>
        </div>
      </div>

      {report.fairness.warning ? (
        <div className="mb-4 flex items-start gap-2.5 rounded-xl border border-warn/40 bg-warn/8 px-4 py-3 text-[12px] leading-relaxed text-text" role="status">
          <AlertTriangle size={16} className="mt-0.5 shrink-0 text-warn" />
          <div>
            <div className="font-semibold">Check service levels before comparing expenditure</div>
            <p className="mt-0.5">{report.fairness.warning}</p>
            <p className="mt-1 text-[11.5px] text-muted">
              Cost per completed task: FCFS {formatMoney(report.fairness.baselineCostPerCompletedTask, currency, 6)} vs candidate{' '}
              {formatMoney(report.fairness.optimisedCostPerCompletedTask, currency, 6)}. Unfinished and failed work is never counted as delivered service.
            </p>
          </div>
        </div>
      ) : null}

      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi
          label="Baseline estimated cost"
          value={formatMoney(savings.baselineCost, currency)}
          sub="FCFS · fixed prepaid + overflow"
          provenance="estimated"
        />
        <Kpi
          label="Optimised estimated cost"
          value={formatMoney(savings.optimisedCost, currency)}
          sub={report.optimisedLabel}
          provenance="estimated"
        />
        <Kpi
          label="FCFS spend minus candidate"
          value={`${savings.negativeSavings ? '−' : ''}${formatMoney(Math.abs(savings.totalCostSavings ?? 0), currency)}`}
          sub={`${formatSignedPercent(savings.relativeSavings)} vs FCFS${savings.relativeSavings === null ? ' (baseline cost is zero)' : ''}`}
          tone={savings.negativeSavings ? 'bad' : savings.totalCostSavings !== null && savings.totalCostSavings > 1e-12 ? 'good' : 'default'}
          provenance="estimated"
        />
        <Kpi
          label="Prepaid utilisation"
          value={`${formatPercent(report.utilisation.baseline)} → ${formatPercent(report.utilisation.optimised)}`}
          sub={`${report.utilisation.improvementPp >= 0 ? '+' : ''}${report.utilisation.improvementPp.toFixed(2)} pp · allocation metric, not cash`}
          provenance="simulated"
        />
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel
          title="Cumulative estimated cost by bucket"
          subtitle="Baseline FCFS vs candidate on the identical prepared scenario. Fixed prepaid cost is included once for both runs."
        >
          <SeriesChart
            data={chartData}
            xKey="label"
            height={260}
            valueFormatter={(v) => formatMoney(v, currency)}
            yFormatter={(v) => `${currency} ${v >= 1000 ? `${(v / 1000).toFixed(1)}K` : v.toFixed(2)}`}
            series={[
              { key: 'baseCumulativeCost', label: 'FCFS cumulative estimated cost', color: CHART.muted, kind: 'line', strokeDasharray: '5 3' },
              { key: 'optCumulativeCost', label: `${report.optimisedLabel} cumulative estimated cost`, color: CHART.accent, kind: 'line' },
            ]}
          />
          <ChartNote>
            Cumulative cost = fixed prepaid fee + overflow cost accumulated through each bucket. Both series use the same editable overflow price.
          </ChartNote>
        </Panel>

        <Panel title="Overflow and unused capacity by bucket" subtitle="Grouped tokens per bucket; zero values are drawn at zero, never omitted.">
          <SeriesChart
            data={chartData}
            xKey="label"
            height={260}
            yFormatter={(v) => formatTokens(v)}
            valueFormatter={(v) => `${formatTokens(v)} tokens`}
            series={[
              { key: 'baseOverflow', label: 'FCFS overflow tokens', color: CHART.bad, kind: 'bar' },
              { key: 'optOverflow', label: 'Candidate overflow tokens', color: CHART.warn, kind: 'bar' },
              { key: 'baseUnused', label: 'FCFS unused prepaid', color: CHART.muted, kind: 'line', strokeDasharray: '4 3' },
              { key: 'optUnused', label: 'Candidate unused prepaid', color: CHART.cyan, kind: 'line', strokeDasharray: '2 3' },
            ]}
          />
          <ChartNote>Unused prepaid capacity expires at each bucket boundary under the simulator, so it is not a cash credit.</ChartNote>
        </Panel>
      </div>

      <div className="mt-4">
        <Panel
          title="Metric-by-metric comparison"
          subtitle="Absolute difference is candidate − baseline. Relative change is N/A when the baseline value is zero or undefined. Rates use percentage points (pp)."
        >
          <div className="overflow-x-auto rounded-lg border border-border">
            <table className="w-full min-w-[760px] border-collapse text-left">
              <thead>
                <tr>
                  <th className="th">Metric</th>
                  <th className="th text-right">FCFS baseline</th>
                  <th className="th text-right">{report.optimisedLabel}</th>
                  <th className="th text-right">Absolute difference</th>
                  <th className="th text-right">Relative change</th>
                  <th className="th text-right">Direction</th>
                </tr>
              </thead>
              <tbody>
                {report.rows.map((r) => (
                  <tr key={r.key}>
                    <td className="td">
                      <div className="font-medium">{r.label}</div>
                      {r.note ? <div className="mt-0.5 text-[11px] leading-snug text-faint">{r.note}</div> : null}
                    </td>
                    <td className="td tabular text-right">{formatComparisonValue(r.baseline, r.unit, currency)}</td>
                    <td className="td tabular text-right">{formatComparisonValue(r.optimised, r.unit, currency)}</td>
                    <td className="td tabular text-right">{formatComparisonDelta(r.absoluteDiff, r.unit, currency)}</td>
                    <td className="td tabular text-right">
                      {r.percentDiff === null ? 'N/A' : r.unit === 'percent' ? `${(r.percentDiff * 100).toFixed(1)}%` : formatSignedPercent(r.percentDiff)}
                    </td>
                    <td className="td text-right">
                      {r.direction === 'better' ? (
                        <span className="badge border-good/35 bg-good/10 text-good">
                          <ArrowUpRight size={11} /> Better
                        </span>
                      ) : r.direction === 'worse' ? (
                        <span className="badge border-bad/35 bg-bad/10 text-bad">
                          <ArrowDownRight size={11} /> Worse
                        </span>
                      ) : r.direction === 'same' ? (
                        <span className="badge border-borderstrong bg-panel2 text-muted">Same</span>
                      ) : (
                        <span className="badge border-borderstrong bg-panel2 text-faint">N/A</span>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            “Better/worse” follows the direction each metric prefers (for example lower cost and lower violations are better; higher completion, on-time
            compliance and utilisation are better). Lower expenditure can reflect fewer completed tasks.
          </p>
        </Panel>
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel title="What changed" subtitle="Derived from the comparison of the two simulated runs.">
          <div className="grid gap-4 sm:grid-cols-2">
            <div>
              <div className="section-label mb-1.5">Improved</div>
              <ul className="flex flex-col gap-1.5 text-[12.5px] text-muted">
                {report.improved.length === 0 ? <li className="text-faint">No metrics improved on these inputs.</li> : null}
                {report.improved.map((s) => (
                  <li key={s} className="flex gap-2">
                    <CheckCircle2 size={13} className="mt-0.5 shrink-0 text-good" /> {s}
                  </li>
                ))}
              </ul>
            </div>
            <div>
              <div className="section-label mb-1.5">Worse or unchanged trade-offs</div>
              <ul className="flex flex-col gap-1.5 text-[12.5px] text-muted">
                {report.worse.length === 0 ? <li className="text-faint">Nothing got worse among compared metrics.</li> : null}
                {report.worse.map((s) => (
                  <li key={s} className="flex gap-2">
                    <AlertTriangle size={13} className="mt-0.5 shrink-0 text-warn" /> {s}
                  </li>
                ))}
              </ul>
            </div>
          </div>
          <div className="mt-4 border-t border-border pt-3">
            <div className="section-label mb-1.5">Trade-offs</div>
            <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
              {report.tradeoffs.map((t, i) => (
                <li key={i}>{t}</li>
              ))}
            </ul>
          </div>
        </Panel>

        <Panel title="Binding constraints, caveats and reproducibility" subtitle="Why the comparison may be limited — stated explicitly.">
          <div className="flex flex-col gap-3">
            <div>
              <div className="section-label mb-1.5">Binding constraints</div>
              <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
                {report.bindingConstraints.map((s, i) => (
                  <li key={i}>{s}</li>
                ))}
              </ul>
            </div>
            <div>
              <div className="section-label mb-1.5">Caveats</div>
              <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
                {report.caveats.map((s, i) => (
                  <li key={i}>{s}</li>
                ))}
              </ul>
            </div>
            <div className="grid gap-2 sm:grid-cols-2">
              <StatRow label="Seed" value={report.reproducible.seed ?? 'N/A'} />
              <StatRow label="Engine" value={report.reproducible.engineVersion} />
              <StatRow label="Scenario" value={config.name} />
              <StatRow label="Input consistency" value="Same scenario object for both runs" />
            </div>
          </div>
        </Panel>
      </div>
    </div>
  );
}
