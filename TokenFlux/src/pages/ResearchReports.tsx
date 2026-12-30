import { useMemo, useState } from 'react';
import { Check, Copy, FileJson, FileText, Printer, RefreshCw } from 'lucide-react';
import { buildExperimentReport, experimentReportToJson, experimentReportToText } from '../engine/export';
import { formatMoney, formatPercent, formatSignedPercent, formatTokens, PRICING_DISCLAIMER } from '../engine/finance';
import { ALGORITHMS, DEFAULT_OBJECTIVE_WEIGHTS } from '../engine/scheduler/model';
import { useExperiment } from '../store/ExperimentContext';
import { copyToClipboard, downloadTextFile } from '../lib/download';
import type { RouteId } from '../lib/useHashRoute';
import { Alert, Badge, EmptyState, PageHeader, Panel, StatRow } from '../components/ui';

export default function ResearchReports({ onNavigate }: { onNavigate: (route: RouteId) => void }) {
  const { config, seeds, customTasks, pricing, benchmark, promptStats, toast } = useExperiment();
  const [copied, setCopied] = useState(false);
  const [nonce, setNonce] = useState(0);

  const report = useMemo(
    () =>
      buildExperimentReport({
        experimentName: config.name,
        workload: config.workload,
        events: config.events,
        weights: config.weights,
        seeds,
        taskSource: customTasks ? 'imported' : 'generated',
        taskCount: customTasks ? customTasks.length : config.workload.taskCount,
        benchmark,
        promptStats,
        pricing,
      }),
    // nonce deliberately included so the "Regenerate" action refreshes generatedAt
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [config, seeds, customTasks, pricing, benchmark, promptStats, nonce],
  );

  const summaryText = useMemo(() => experimentReportToText(report), [report]);

  const handleCopy = async () => {
    const ok = await copyToClipboard(summaryText);
    if (ok) {
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1800);
      toast('Report summary copied to clipboard (no prompt text).', 'success');
    } else {
      toast('Clipboard is unavailable in this browser.', 'warn');
    }
  };

  const handlePrint = () => {
    try {
      window.print();
    } catch {
      toast('Printing is not available in this browser.', 'warn');
    }
  };

  const currency = config.workload.currency;
  const w = config.workload;

  return (
    <div className="fade-in">
      <div data-print="hide">
        <PageHeader
          title="Research Reports"
          description="Generate a self-contained, previewable experiment report from the current configuration, benchmark results and prompt-level token statistics. Reports never include prompt text, imported task contents or credentials; exports are created locally in your browser."
          actions={
            <>
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => setNonce((n) => n + 1)}>
                <RefreshCw size={13} /> Regenerate preview
              </button>
              <button type="button" className="btn btn-secondary btn-sm" onClick={handleCopy}>
                {copied ? <Check size={13} /> : <Copy size={13} />} {copied ? 'Copied' : 'Copy summary'}
              </button>
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadTextFile('tokenflux-experiment-report.txt', summaryText, 'text/plain;charset=utf-8')}>
                <FileText size={13} /> Export .txt
              </button>
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadTextFile('tokenflux-experiment-report.json', experimentReportToJson(report), 'application/json;charset=utf-8')}>
                <FileJson size={13} /> Export .json
              </button>
              <button type="button" className="btn btn-primary btn-sm" onClick={handlePrint}>
                <Printer size={13} /> Print / PDF
              </button>
            </>
          }
        />

        <Alert tone="info" title="What is inside (and what is deliberately left out)">
          The report includes configuration, input assumptions, aggregate results, per-seed metrics, limitations and methodology. It never includes prompt text, per-task imported records, saved experiment contents or any conversation content. Prompt statistics are token counts only. Everything is generated locally with <span className="mono">buildExperimentReport</span>; no request is sent anywhere.
        </Alert>

        {!benchmark ? (
          <div className="mt-4">
            <Panel title="Results section is currently empty">
              <EmptyState
                title="No benchmark attached to this report"
                description="The report will include the configuration, assumptions, prompt statistics (if any), limitations and methodology. Run a benchmark to populate the results section with the six-algorithm comparison."
                action={
                  <div className="flex flex-wrap justify-center gap-2">
                    <button type="button" className="btn btn-primary" onClick={() => onNavigate('benchmarks')}>
                      Open Algorithm Benchmarks
                    </button>
                    <button type="button" className="btn btn-secondary" onClick={() => onNavigate('simulation')}>
                      Open Simulation Lab
                    </button>
                  </div>
                }
              />
            </Panel>
          </div>
        ) : null}
      </div>

      <article className="print-report mt-4 rounded-xl border border-border bg-panel p-5 sm:p-7">
        <header className="flex flex-wrap items-start justify-between gap-3 border-b border-border pb-4">
          <div>
            <div className="section-label mb-1">TokenFlux · Research Report</div>
            <h2 className="text-[24px] leading-tight font-semibold tracking-tight text-text">{report.experimentName}</h2>
            <p className="mt-1 text-[12px] text-muted">
              Generated {new Date(report.generatedAt).toLocaleString()} · App version {report.version} · Kind: <span className="mono">{report.kind}</span>
            </p>
          </div>
          <div className="flex flex-wrap gap-1.5">
            <Badge tone="cyan">Measured + simulated + estimated</Badge>
            <Badge tone="neutral">Generated locally</Badge>
          </div>
        </header>

        <section className="mt-4">
          <h2 className="text-[15px] font-semibold text-text">1. Configuration and inputs</h2>
          <div className="mt-2 grid gap-x-8 gap-y-0 sm:grid-cols-2">
            <StatRow label="Tasks" value={`${report.configuration.taskCount.toLocaleString('en-US')} (${report.configuration.taskSource}${customTasks ? '; task contents not included' : ' generator'})`} />
            <StatRow label="Horizon" value={`${w.periods} buckets × ${w.bucketHours}h`} />
            <StatRow label="Total prepaid capacity" value={`${formatTokens(w.totalCapacity)} tokens (${w.capacityDistribution})`} />
            <StatRow label="Fixed utilisation reserved" value={formatPercent(w.fixedUtilisation)} />
            <StatRow label="Arrival profile" value={w.arrivalProfile} />
            <StatRow label="Peak buckets" value={w.peakPeriods.length > 0 ? w.peakPeriods.map((p) => `B${p}`).join(', ') : 'None selected'} />
            <StatRow label="Urgent / flexible ratio targets" value={`${formatPercent(w.urgentRatio)} / ${formatPercent(w.flexRatio)}`} />
            <StatRow label="Base failure probability / retry limit" value={`${formatPercent(w.failureRate)} per attempt · ${w.retryLimit} retries`} />
            <StatRow
              label="Simulated validation rejection / retries"
              value={
                w.validationFailureRate > 0
                  ? `${formatPercent(w.validationFailureRate)} per execution-successful output · ${w.validationRetryLimit} retries · ${w.validationRetryBackoff}-bucket base backoff (synthetic reliability roll, not the deterministic JSON validator)`
                  : 'Off (0%) — deterministic JSON validation is a separate tool'
              }
            />
            <StatRow label="Deadline window" value={`${w.minDeadlineBuckets}–${w.maxDeadlineBuckets} buckets after arrival`} />
            <StatRow label="Mean task tokens / log spread" value={`${formatTokens(w.meanTokens)} · σ=${w.tokenSpread.toFixed(2)}`} />
            <StatRow label="Seeds" value={report.configuration.seeds.join(', ')} />
            <StatRow label="Failure events" value={config.events.length === 0 ? 'None' : `${config.events.length} applied`} />
          </div>
          {config.events.length > 0 ? (
            <ul className="mt-2 list-disc space-y-0.5 pl-4 text-[12px] text-muted">
              {config.events.map((e) => (
                <li key={e.id}>
                  <span className="mono">{e.type}</span> in buckets {e.startPeriod}–{e.endPeriod}, magnitude {e.magnitude}
                  {e.label ? ` — ${e.label}` : ''}
                </li>
              ))}
            </ul>
          ) : null}
        </section>

        <section className="mt-5">
          <h2 className="text-[15px] font-semibold text-text">2. Input assumptions (illustrative, user-editable)</h2>
          <div className="mt-2 grid gap-x-8 gap-y-0 sm:grid-cols-2">
            <StatRow label="Pricing currency" value={currency} />
            <StatRow label="Prompt input price (illustrative)" value={`${currency} ${report.inputAssumptions.pricing.inputPricePerMillion} / 1M tokens`} />
            <StatRow label="Prompt output price (illustrative)" value={`${currency} ${report.inputAssumptions.pricing.outputPricePerMillion} / 1M tokens`} />
            <StatRow label="Overflow price (illustrative)" value={`${currency} ${w.overflowPricePerMillion} / 1M overflow tokens`} />
            <StatRow label="Prepaid fixed cost per run" value={formatMoney(w.prepaidFixedCost, currency, 2)} />
            <StatRow label="Baseline algorithm" value="FCFS Baseline" />
          </div>
          <p className="mt-2 text-[11.5px] leading-relaxed text-muted">{PRICING_DISCLAIMER} {report.inputAssumptions.objectiveWeightsNote}</p>
          <div className="mt-2 grid grid-cols-2 gap-x-6 gap-y-0 sm:grid-cols-3">
            {(Object.keys(DEFAULT_OBJECTIVE_WEIGHTS) as (keyof typeof DEFAULT_OBJECTIVE_WEIGHTS)[]).map((k) => (
              <StatRow key={k} label={`Weight: ${k}`} value={config.weights[k]} />
            ))}
          </div>
        </section>

        <section className="mt-5">
          <h2 className="text-[15px] font-semibold text-text">3. Prompt-level token statistics</h2>
          {report.promptStatistics ? (
            <>
              <div className="mt-2 grid gap-x-8 gap-y-0 sm:grid-cols-2">
                <StatRow label="Tokenizer encoding" value={report.promptStatistics.encoding} />
                <StatRow label="Optimisation mode" value={report.promptStatistics.mode} />
                <StatRow label="Original tokens (measured)" value={report.promptStatistics.originalTokens.toLocaleString('en-US')} />
                <StatRow label="Optimised tokens (measured)" value={report.promptStatistics.optimisedTokens.toLocaleString('en-US')} />
                <StatRow label="Tokens saved (measured)" value={report.promptStatistics.tokensSaved.toLocaleString('en-US')} />
                <StatRow label="Reduction (measured)" value={formatPercent(report.promptStatistics.reductionFraction)} />
              </div>
              <p className="mt-2 text-[11.5px] leading-relaxed text-muted">
                Prompt text is not included in this report or in any export. Token counts were computed locally with a bundled tokenizer. Structural prompt transformations do not establish semantic equivalence; always review changes before production use.
              </p>
            </>
          ) : (
            <p className="mt-2 text-[12.5px] text-muted">
              No prompt statistics recorded in this session. The Token Optimiser never persists prompt text; run an optimisation there to attach token counts to this report.
            </p>
          )}
        </section>

        <section className="mt-5">
          <h2 className="text-[15px] font-semibold text-text">4. Aggregated simulation results</h2>
          {report.results ? (
            <>
              <p className="mt-1 text-[12px] leading-relaxed text-muted">
                Mean values across {report.configuration.seeds.length} seed{report.configuration.seeds.length === 1 ? '' : 's'} (FCFS is the baseline). {report.results.algorithms.some((a) => a.perSeedMetrics.length < report.configuration.seeds.length) ? 'Warning: at least one algorithm has fewer complete seeds than requested (partial or cancelled run). ' : ''}
                Task demand, schedules, failures and allocations are simulated deterministically. Costs are estimates from illustrative prices.
              </p>
              <div className="mt-3 overflow-x-auto rounded-lg border border-border">
                <table className="w-full min-w-[860px] border-collapse text-left">
                  <thead>
                    <tr>
                      <th className="th">Algorithm</th>
                      <th className="th text-right">Seeds</th>
                      <th className="th text-right">Mean cost</th>
                      <th className="th text-right">FCFS spend minus candidate</th>
                      <th className="th text-right">Relative</th>
                      <th className="th text-right">Overflow tokens</th>
                      <th className="th text-right">Unused prepaid</th>
                      <th className="th text-right">Completion</th>
                      <th className="th text-right">On-time</th>
                      <th className="th text-right">Objective</th>
                      <th className="th text-right">Compute ms (measured)</th>
                    </tr>
                  </thead>
                  <tbody>
                    {report.results.algorithms.map((a) => (
                      <tr key={a.algorithm}>
                        <td className="td">
                          <span className="font-medium">{a.label}</span>
                          {a.algorithm === report.results?.baselineAlgorithm ? <span className="ml-1.5 text-[10.5px] text-faint">(baseline)</span> : null}
                        </td>
                        <td className="td tabular text-right">{a.perSeedMetrics.length}</td>
                        <td className="td tabular text-right">{formatMoney(a.aggregates.totalEstimatedCost?.mean ?? null, currency)}</td>
                        <td className="td tabular text-right">{a.algorithm === 'fcfs' ? '—' : `${a.meanTotalCostSavings > 0 ? '+' : ''}${formatMoney(a.meanTotalCostSavings, currency)}`}</td>
                        <td className="td tabular text-right">{a.algorithm === 'fcfs' ? '—' : formatSignedPercent(a.meanRelativeSavings)}</td>
                        <td className="td tabular text-right">{formatTokens(a.aggregates.overflowTokens?.mean ?? null)}</td>
                        <td className="td tabular text-right">{formatTokens(a.aggregates.unusedPrepaid?.mean ?? null)}</td>
                        <td className="td tabular text-right">{formatPercent(a.aggregates.completionRate?.mean ?? null)}</td>
                        <td className="td tabular text-right">{formatPercent(a.aggregates.deadlineCompliance?.mean ?? null)}</td>
                        <td className="td tabular text-right">{a.meanObjectiveTotal.toFixed(4)}</td>
                        <td className="td tabular text-right">{a.meanComputeTimeMs.toFixed(2)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              {benchmark?.cancelled ? (
                <p className="mt-2 text-[12px] font-medium text-warn">
                  This benchmark was cancelled after {benchmark.totalRuns} of {seeds.length * ALGORITHMS.length} planned runs; the results are partial.
                </p>
              ) : null}
              {report.results.scenarioStats ? (
                <div className="mt-3 grid gap-x-8 gap-y-0 sm:grid-cols-2">
                  <StatRow label="First-seed modelled demand" value={`${formatTokens(report.results.scenarioStats.totalDemandTokens)} tokens`} />
                  <StatRow label="First-seed available prepaid (after fixed use & events)" value={`${formatTokens(report.results.scenarioStats.totalAvailable)} tokens`} />
                  <StatRow label="Tasks adjusted by demand spikes" value={report.results.scenarioStats.spikeAdjustedTaskCount.toLocaleString('en-US')} />
                  <StatRow label="Prepaid fixed cost (same for every algorithm)" value={formatMoney(report.results.scenarioStats.totalPrepaidCost, currency, 2)} />
                </div>
              ) : null}
            </>
          ) : (
            <p className="mt-2 text-[12.5px] text-muted">No benchmark has been run for this experiment.</p>
          )}
        </section>

        {report.promptStatistics && report.results ? (
          <section className="mt-5">
            <h2 className="text-[15px] font-semibold text-text">5. Note on combining prompt and scheduling savings</h2>
            <p className="mt-1 text-[12px] leading-relaxed text-muted">
              Prompt-level token savings and scheduling-level cost savings are computed on different layers and are reported separately. Adding them together would be illustrative only: if compressed prompt tokens would otherwise have been overflow tokens in the simulation, summing both would double-count part of the benefit. No combined saving is claimed in this report.
            </p>
          </section>
        ) : null}

        <section className="mt-5">
          <h2 className="text-[15px] font-semibold text-text">6. Limitations</h2>
          <ul className="mt-2 list-disc space-y-1 pl-4 text-[12px] leading-relaxed text-muted">
            {report.limitations.map((l, i) => (
              <li key={i}>{l}</li>
            ))}
          </ul>
        </section>

        <section className="mt-5">
          <h2 className="text-[15px] font-semibold text-text">7. Methodology summary</h2>
          <ul className="mt-2 list-disc space-y-1 pl-4 text-[12px] leading-relaxed text-muted">
            {report.methodology.map((m, i) => (
              <li key={i}>{m}</li>
            ))}
          </ul>
        </section>

        <footer className="mt-6 border-t border-border pt-3 text-[11px] text-faint">
          TokenFlux {report.version} · Developed by Pratham Patil · AI-assisted prototype — generated entirely in-browser; no prompt text included.
        </footer>
      </article>
    </div>
  );
}
