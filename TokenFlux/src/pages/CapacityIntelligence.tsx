import { useEffect, useMemo, useRef, useState } from 'react';
import { FileUp, RefreshCw } from 'lucide-react';
import {
  DEFAULT_FORECAST_PARAMS,
  DEFAULT_SYNTHETIC_HISTORY,
  FORECAST_METHODS,
  generateSyntheticHistory,
  parseHistoryFile,
  runForecast,
  sanitizeForecastParams,
  sanitizeSyntheticParams,
  evaluateForecastAgainstCapacity,
  MAX_HISTORY_BYTES,
  type ForecastMethod,
  type ForecastParams,
  type HistoryPoint,
  type SyntheticHistoryParams,
} from '../engine/forecast';
import { formatInt, formatNumber, formatPercent, formatTokens } from '../engine/finance';
import { generateCapacity } from '../engine/workload';
import { useExperiment } from '../store/ExperimentContext';
import { CHART, ChartNote, SeriesChart } from '../components/charts';
import { Alert, Badge, Kpi, NumberInput, PageHeader, Panel, SelectField, StatRow, Toggle } from '../components/ui';

const METHOD_OPTIONS = FORECAST_METHODS.map((m) => ({ value: m.id, label: m.label }));

function averageExperimentCapacity(capacities: { prepaidAvailable: number }[]): number {
  if (capacities.length === 0) return 0;
  return Math.round(capacities.reduce((a, b) => a + b.prepaidAvailable, 0) / capacities.length);
}

export default function CapacityIntelligence() {
  const { config, toast } = useExperiment();
  const [params, setParams] = useState<ForecastParams>({ ...DEFAULT_FORECAST_PARAMS });
  const [synth, setSynth] = useState<SyntheticHistoryParams>({ ...DEFAULT_SYNTHETIC_HISTORY });
  const [history, setHistory] = useState<HistoryPoint[]>(() => generateSyntheticHistory(DEFAULT_SYNTHETIC_HISTORY));
  const [historySource, setHistorySource] = useState<'synthetic' | 'imported'>('synthetic');
  const [importErrors, setImportErrors] = useState<string[]>([]);
  const [capacityOverride, setCapacityOverride] = useState<number | null>(null);
  const [smoothSeries, setSmoothSeries] = useState(true);
  const fileRef = useRef<HTMLInputElement | null>(null);

  const experimentAverage = useMemo(() => averageExperimentCapacity(generateCapacity(config.workload)), [config.workload]);
  const plannedCapacity = capacityOverride ?? experimentAverage;

  const sanitizedParams = useMemo(() => sanitizeForecastParams(params), [params]);
  const demand = useMemo(() => history.map((h) => h.demand), [history]);
  const result = useMemo(() => runForecast(demand, sanitizedParams), [demand, sanitizedParams]);

  const futureLabels = useMemo(() => {
    const lastPeriod = history[history.length - 1]?.period ?? 0;
    return result.predictions.map((_, i) => `P${lastPeriod + i + 1}`);
  }, [history, result.predictions]);

  const evaluation = useMemo(
    () => (result.ok ? evaluateForecastAgainstCapacity(result.predictions, result.predictions.map(() => plannedCapacity)) : []),
    [result, plannedCapacity],
  );

  const chartData = useMemo(() => {
    const rows: Record<string, unknown>[] = history.map((h) => ({
      label: `P${h.period}`,
      history: h.demand,
      forecast: null as number | null,
      capacity: null as number | null,
    }));
    if (rows.length > 0) {
      // Anchor the dashed forecast line to the last observed point so the trend is easy to read.
      rows[rows.length - 1]!.forecast = history[history.length - 1]!.demand;
    }
    result.predictions.forEach((p, i) => {
      rows.push({ label: futureLabels[i] ?? `P+${i + 1}`, history: null as number | null, forecast: p, capacity: plannedCapacity });
    });
    return rows;
  }, [history, result.predictions, futureLabels, plannedCapacity]);

  const holdoutData = useMemo(
    () =>
      result.holdout.points
        .filter((p) => p.predicted !== null && p.index >= 0 && p.index < history.length)
        .map((p) => ({
          label: `P${history[p.index]!.period}`,
          actual: p.actual,
          predicted: p.predicted,
        })),
    [result.holdout.points, history],
  );

  useEffect(() => {
    setImportErrors([]);
  }, [history]);

  const updateParam = <K extends keyof ForecastParams>(key: K, value: ForecastParams[K]) => {
    setParams((prev) => ({ ...prev, [key]: value }));
  };
  const updateSynth = <K extends keyof SyntheticHistoryParams>(key: K, value: SyntheticHistoryParams[K]) => {
    setSynth((prev) => ({ ...prev, [key]: value }));
  };

  const regenerate = () => {
    const clean = sanitizeSyntheticParams(synth);
    setSynth(clean);
    setHistory(generateSyntheticHistory(clean));
    setHistorySource('synthetic');
    setImportErrors([]);
    toast(`Generated ${clean.points} synthetic demand observations (seed ${clean.seed}).`, 'success');
  };

  const handleFile = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = '';
    if (!file) return;
    if (file.size > MAX_HISTORY_BYTES) {
      setImportErrors([`File is ${(file.size / 1_000_000).toFixed(2)} MB; the limit is ${MAX_HISTORY_BYTES / 1_000_000} MB.`]);
      return;
    }
    try {
      const text = await file.text();
      const parsed = parseHistoryFile(file.name, text);
      if (!parsed.ok) {
        setImportErrors(parsed.errors.slice(0, 8));
        return;
      }
      setHistory(parsed.points);
      setHistorySource('imported');
      setImportErrors([]);
      toast(`Imported ${parsed.points.length} demand observations from ${file.name}.`, 'success');
    } catch (err) {
      setImportErrors([`Could not read file: ${err instanceof Error ? err.message : String(err)}`]);
    }
  };

  const metrics = result.holdout.metrics;
  const totalPredicted = evaluation.reduce((a, r) => a + r.demand, 0);
  const totalCapacity = evaluation.reduce((a, r) => a + r.capacity, 0);
  const totalUnused = evaluation.reduce((a, r) => a + r.unusedCapacity, 0);
  const totalOverload = evaluation.reduce((a, r) => a + r.overload, 0);
  const methodLabel = FORECAST_METHODS.find((m) => m.id === sanitizedParams.method)?.label ?? sanitizedParams.method;

  return (
    <div className="fade-in">
      <PageHeader
        title="Capacity Intelligence"
        description="Forecast future token demand from a demand history series and compare it against planned prepaid capacity. Methods are transparent statistical baselines evaluated on a strictly chronological holdout — no future data leaks into any prediction."
        badge={<Badge tone="cyan">Statistical baselines</Badge>}
      />

      <div className="grid gap-4 xl:grid-cols-[380px_1fr]">
        <div className="flex flex-col gap-4">
          <Panel
            title="Demand history"
            subtitle={
              historySource === 'synthetic'
                ? `Synthetic series · ${history.length} observations · generated on this device`
                : `Imported series · ${history.length} observations · processed locally`
            }
            actions={<Badge tone={historySource === 'synthetic' ? 'neutral' : 'accent'}>{historySource === 'synthetic' ? 'Simulated' : 'User data'}</Badge>}
          >
            <div className="flex flex-wrap gap-2">
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => fileRef.current?.click()}>
                <FileUp size={13} /> Import CSV / JSON
              </button>
              <button type="button" className="btn btn-primary btn-sm" onClick={regenerate}>
                <RefreshCw size={13} /> Generate synthetic series
              </button>
              <input ref={fileRef} type="file" accept=".csv,.json,text/csv,application/json" className="hidden" onChange={handleFile} aria-label="Import demand history file" />
            </div>
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
              CSV: <span className="mono">period,demand</span> (or a single <span className="mono">demand</span> column). JSON: array of numbers, <span className="mono">{'{'}period, demand{'}'}</span> objects, or an object with a <span className="mono">history</span>, <span className="mono">points</span> or <span className="mono">demand</span> array. Max {(MAX_HISTORY_BYTES / 1_000_000).toFixed(0)} MB.
            </p>
            {importErrors.length > 0 ? (
              <div className="mt-2">
                <Alert tone="error" title="Import rejected — nothing was changed">
                  <ul className="mt-1 list-disc space-y-0.5 pl-4">
                    {importErrors.map((e, i) => (
                      <li key={i}>{e}</li>
                    ))}
                  </ul>
                </Alert>
              </div>
            ) : null}

            <div className="mt-3 grid grid-cols-2 gap-3">
              <NumberInput label="Synthetic points" value={synth.points} onChange={(v) => updateSynth('points', v)} min={4} max={240} integer hint="4–240 observations" />
              <NumberInput label="Synthetic seed" value={synth.seed} onChange={(v) => updateSynth('seed', v)} min={1} integer hint="Deterministic noise" />
              <NumberInput label="Base demand" value={synth.baseDemand} onChange={(v) => updateSynth('baseDemand', v)} min={0} step={1000} suffix="tok" />
              <NumberInput label="Trend / period" value={synth.trendPerPeriod} onChange={(v) => updateSynth('trendPerPeriod', v)} step={250} suffix="tok" />
              <NumberInput label="Season amplitude" value={synth.seasonAmplitude} onChange={(v) => updateSynth('seasonAmplitude', v)} min={0} max={1} step={0.01} hint="0–1 fraction of base" />
              <NumberInput label="Noise ratio" value={synth.noiseRatio} onChange={(v) => updateSynth('noiseRatio', v)} min={0} max={1} step={0.01} hint="0–1 uniform noise" />
              <NumberInput label="Season length" value={synth.seasonLength} onChange={(v) => updateSynth('seasonLength', v)} min={2} max={24} integer suffix="periods" />
            </div>
            <p className="mt-2 text-[11px] leading-snug text-faint">These parameters apply when you press “Generate synthetic series”; imported data is not modified.</p>
          </Panel>

          <Panel title="Forecast method" subtitle="Choose a transparent baseline and its parameters. All methods are computed from the historical series only.">
            <SelectField label="Method" value={params.method} onChange={(v) => updateParam('method', v as ForecastMethod)} options={METHOD_OPTIONS} />
            <p className="mt-2 rounded-lg border border-border bg-panel2 px-3 py-2 text-[12px] leading-relaxed text-muted">
              {FORECAST_METHODS.find((m) => m.id === sanitizedParams.method)?.description}
            </p>
            <div className="mt-3 grid grid-cols-2 gap-3">
              <NumberInput label="Moving-average window" value={params.movingAverageWindow} onChange={(v) => updateParam('movingAverageWindow', v)} min={1} max={24} integer suffix="pts" disabled={sanitizedParams.method !== 'moving-average'} hint="Needs at least W observations" />
              <NumberInput label="Smoothing alpha (α)" value={params.alpha} onChange={(v) => updateParam('alpha', v)} min={0.01} max={0.99} step={0.01} disabled={sanitizedParams.method !== 'exponential-smoothing'} hint="Higher = faster reaction" />
              <NumberInput label="Season length" value={params.seasonLength} onChange={(v) => updateParam('seasonLength', v)} min={2} max={24} integer suffix="pts" disabled={sanitizedParams.method !== 'seasonal-baseline'} hint="Needs ≥ 2 full seasons" />
              <NumberInput label="Forecast horizon" value={params.horizon} onChange={(v) => updateParam('horizon', v)} min={1} max={48} integer suffix="buckets" hint="Future buckets to predict" />
              <NumberInput label="Holdout fraction" value={params.holdoutFraction} onChange={(v) => updateParam('holdoutFraction', v)} min={0.1} max={0.5} step={0.05} hint="Chronological tail, 10–50%" />
              <NumberInput label="Planned capacity / bucket" value={capacityOverride ?? experimentAverage} onChange={(v) => setCapacityOverride(v)} min={0} step={1000} suffix="tok" hint={`Experiment average: ${formatTokens(experimentAverage)}`} />
            </div>
            {capacityOverride !== null ? (
              <button type="button" className="btn btn-ghost btn-sm mt-2 !px-0 text-accentstrong" onClick={() => setCapacityOverride(null)}>
                Use current experiment average ({formatTokens(experimentAverage)} tokens/bucket)
              </button>
            ) : null}
          </Panel>

          <Alert tone="info" title="What this page does and does not claim">
            Forecasts are simple statistical baselines, not trained machine-learning models. Accuracy is measured only on the held-out tail of this series; the holdout is small, so error metrics are indicative. Overload against planned capacity is a planning signal, not a prediction of provider throttling.
          </Alert>
        </div>

        <div className="flex min-w-0 flex-col gap-4">
          {!result.ok ? (
            <Alert tone="warn" title="Forecast unavailable for this method and history">
              {result.error} {result.holdout.metrics === null ? 'No accuracy metrics are reported when the method cannot be evaluated.' : ''}
            </Alert>
          ) : null}

          <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <Kpi label="Next-bucket forecast" value={result.predictions[0] !== undefined ? formatTokens(result.predictions[0]) : 'N/A'} sub={`${methodLabel} · ${sanitizedParams.horizon}-bucket horizon`} provenance="simulated" />
            <Kpi label="Holdout MAE" value={metrics ? formatInt(metrics.mae) : 'N/A'} sub={metrics ? `${metrics.evaluatedPoints} test point(s) · train ${metrics.trainSize} · test ${metrics.testSize}` : result.holdout.message} provenance="simulated" />
            <Kpi label="Holdout RMSE" value={metrics ? formatInt(metrics.rmse) : 'N/A'} sub="Penalises large misses more than MAE" provenance="simulated" />
            <Kpi label="Holdout WAPE" value={metrics ? formatPercent(metrics.wape) : 'N/A'} sub={metrics && metrics.wape === null ? 'N/A: actual holdout demand sums to zero' : 'Σ|error| ÷ Σ actual demand'} provenance="simulated" />
          </div>

          <Panel
            title="History and demand forecast"
            subtitle={`${history.length} observed period(s) · ${result.ok ? result.predictions.length : 0} forecast bucket(s) · planned capacity ${formatTokens(plannedCapacity)} tokens per future bucket`}
            actions={
              <div className="flex items-center gap-2">
                <Badge tone="neutral">x-axis: period</Badge>
                <Badge tone="cyan">Simulated / user data</Badge>
              </div>
            }
          >
            <SeriesChart
              data={chartData}
              xKey="label"
              height={320}
              curve={smoothSeries ? 'monotone' : 'linear'}
              valueFormatter={(v) => `${formatInt(v)} tokens`}
              yFormatter={(v) => formatTokens(v)}
              series={[
                { key: 'history', label: 'Observed demand', color: CHART.cyan, kind: 'line', hideDot: history.length > 30, strokeWidth: 2.2 },
                { key: 'forecast', label: 'Forecast (dashed, anchored at last observation)', color: CHART.accent, kind: 'line', strokeDasharray: '5 4', hideDot: true },
                { key: 'capacity', label: 'Planned prepaid capacity', color: CHART.warn, kind: 'line', strokeDasharray: '2 3', hideDot: true },
              ]}
            />
            <ChartNote>
              The forecast line begins at the last observed value only as a visual anchor; the first genuine future prediction is the next bucket after the last observation. Capacity is shown for future buckets only and uses the same planned tokens-per-bucket for every future bucket.
            </ChartNote>
          </Panel>

          <div className="grid gap-4 xl:grid-cols-2">
            <Panel
              title="Chronological holdout evaluation"
              subtitle="Each holdout point is predicted using only observations that precede it. No future values are used, and no shuffling occurs."
              actions={<Badge tone="cyan">No leakage</Badge>}
            >
              {metrics ? (
                <div className="grid grid-cols-2 gap-2">
                  <StatRow label="Train observations" value={metrics.trainSize} />
                  <StatRow label="Holdout observations" value={metrics.testSize} />
                  <StatRow label="Evaluated points" value={metrics.evaluatedPoints} />
                  <StatRow label="Method" value={methodLabel} />
                  <StatRow label="MAE" value={`${formatNumber(metrics.mae, 2)} tokens`} />
                  <StatRow label="RMSE" value={`${formatNumber(metrics.rmse, 2)} tokens`} />
                  <StatRow label="WAPE" value={metrics.wape === null ? 'N/A' : formatPercent(metrics.wape)} />
                  <StatRow label="Used observations" value={result.usedObservations} />
                </div>
              ) : (
                <p className="text-[12.5px] text-muted">{result.holdout.message}</p>
              )}
              {holdoutData.length > 0 ? (
                <div className="mt-3">
                  <SeriesChart
                    data={holdoutData}
                    xKey="label"
                    height={220}
                    valueFormatter={(v) => `${formatInt(v)} tokens`}
                    yFormatter={(v) => formatTokens(v)}
                    series={[
                      { key: 'actual', label: 'Actual (holdout)', color: CHART.cyan, kind: 'line' },
                      { key: 'predicted', label: 'Predicted one-step-ahead', color: CHART.accent, kind: 'line', strokeDasharray: '4 3' },
                    ]}
                  />
                </div>
              ) : null}
              <p className="mt-2 text-[11.5px] leading-relaxed text-faint">{result.holdout.message}</p>
            </Panel>

            <Panel
              title="Forecast vs planned capacity"
              subtitle="Predicted demand is compared with planned prepaid tokens per future bucket. Overload means predicted demand exceeds planned capacity; under-use means capacity would expire unused."
              actions={
                <Toggle
                  label="Smooth series"
                  checked={smoothSeries}
                  onChange={setSmoothSeries}
                  hint=""
                />
              }
            >
              {result.ok && evaluation.length > 0 ? (
                <>
                  <div className="grid grid-cols-3 gap-2">
                    <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
                      <div className="section-label">Predicted demand</div>
                      <div className="tabular mt-0.5 text-[16px] font-semibold text-text">{formatTokens(totalPredicted)}</div>
                    </div>
                    <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
                      <div className="section-label">Predicted unused</div>
                      <div className={`tabular mt-0.5 text-[16px] font-semibold ${totalUnused > 0 ? 'text-warn' : 'text-text'}`}>{formatTokens(totalUnused)}</div>
                    </div>
                    <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
                      <div className="section-label">Predicted overload</div>
                      <div className={`tabular mt-0.5 text-[16px] font-semibold ${totalOverload > 0 ? 'text-bad' : 'text-good'}`}>{formatTokens(totalOverload)}</div>
                    </div>
                  </div>
                  <div className="mt-3 max-h-[260px] overflow-auto rounded-lg border border-border">
                    <table className="w-full border-collapse text-left">
                      <thead className="sticky top-0 bg-panel2">
                        <tr>
                          <th className="th">Future bucket</th>
                          <th className="th text-right">Predicted demand</th>
                          <th className="th text-right">Planned capacity</th>
                          <th className="th text-right">Unused</th>
                          <th className="th text-right">Overload</th>
                        </tr>
                      </thead>
                      <tbody>
                        {evaluation.map((row, i) => (
                          <tr key={i}>
                            <td className="td">{futureLabels[i] ?? `+${i + 1}`}</td>
                            <td className="td tabular text-right">{formatInt(row.demand)}</td>
                            <td className="td tabular text-right">{formatInt(row.capacity)}</td>
                            <td className={`td tabular text-right ${row.unusedCapacity > 0 ? 'text-warn' : ''}`}>{formatInt(row.unusedCapacity)}</td>
                            <td className={`td tabular text-right ${row.overload > 0 ? 'text-bad' : ''}`}>{formatInt(row.overload)}</td>
                          </tr>
                        ))}
                      </tbody>
                      <tfoot>
                        <tr className="bg-panel2 font-medium">
                          <td className="td">Total</td>
                          <td className="td tabular text-right">{formatInt(totalPredicted)}</td>
                          <td className="td tabular text-right">{formatInt(totalCapacity)}</td>
                          <td className="td tabular text-right">{formatInt(totalUnused)}</td>
                          <td className="td tabular text-right">{formatInt(totalOverload)}</td>
                        </tr>
                      </tfoot>
                    </table>
                  </div>
                  <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
                    Planned capacity is an editable planning assumption, not a provider quote. “Smooth series” toggles the chart interpolation only; tables always show the exact computed values. Predictions are rounded to whole tokens for display.
                  </p>
                </>
              ) : (
                <p className="text-[12.5px] text-muted">No forecast evaluation is available. Adjust the method or provide a longer history series.</p>
              )}
            </Panel>
          </div>

          <Panel title="Method notes" subtitle="Transparency about what generated these numbers.">
            <ul className="list-disc space-y-1.5 pl-4 text-[12px] leading-relaxed text-muted">
              {result.notes.map((n, i) => (
                <li key={i}>{n}</li>
              ))}
              <li>
                History source: <span className="text-text">{historySource === 'synthetic' ? 'deterministic synthetic generator (trend + sinusoidal seasonality + seeded uniform noise)' : 'user-imported series'}</span>
                {historySource === 'synthetic' ? ' — simulated, not real provider telemetry.' : ' — supplied by you and processed only in this tab.'}
              </li>
              <li>WAPE is reported as N/A when actual holdout demand sums to zero, because the ratio is undefined rather than zero.</li>
            </ul>
          </Panel>
        </div>
      </div>
    </div>
  );
}
