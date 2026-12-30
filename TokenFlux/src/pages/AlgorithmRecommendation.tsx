import { useMemo, useState } from 'react';
import { AlertTriangle, Compass, Download, FlaskConical, Layers, Scale, ShieldCheck } from 'lucide-react';
import {
  buildRecommendation,
  objectivePreset,
  OBJECTIVE_IDS,
  RECOMMENDATION_OBJECTIVES,
  recommendationSavingsSummary,
  recommendationToText,
  type RecommendationObjective,
} from '../engine/recommendation';
import { buildScenario } from '../engine/scenarioBuild';
import { formatNumber, formatPercent } from '../engine/finance';
import { useExperiment } from '../store/ExperimentContext';
import { Badge, Kpi, PageHeader, Panel, SelectField, StatRow } from '../components/ui';
import { CHART, ChartNote, SeriesChart } from '../components/charts';
import { downloadTextFile } from '../lib/download';
import type { RouteId } from '../lib/useHashRoute';

export default function AlgorithmRecommendation({ onNavigate }: { onNavigate?: (route: RouteId) => void }) {
  const { config, customTasks, benchmark, toast } = useExperiment();
  const [objective, setObjective] = useState<RecommendationObjective>('balanced');

  const scenario = useMemo(
    () => buildScenario(config.workload, customTasks, config.events),
    [config.workload, config.events, customTasks],
  );

  const recommendation = useMemo(
    () =>
      buildRecommendation({
        scenario,
        objective,
        benchmark,
        tasksImported: customTasks !== null,
        weights: config.weights,
      }),
    [scenario, objective, benchmark, customTasks, config.weights],
  );

  const r = recommendation;
  const preset = objectivePreset(objective);
  const isBenchmark = r.mode === 'retrospective-benchmark';

  // Compact labels for chart to avoid overlap.
  const scoreChartData = r.alternatives.flatMap((a) => (a.score === null ? [] : [{ label: a.label.split(' ')[0] ?? a.algorithm, score: a.score }]));

  const exportReport = () => {
    downloadTextFile(`tokenflux-recommendation-${objective}.txt`, recommendationToText(r), 'text/plain;charset=utf-8');
    toast('Recommendation report downloaded.', 'success');
  };

  return (
    <div className="fade-in">
      <PageHeader
        title="Adaptive Algorithm Recommendation"
        badge={<Badge tone={isBenchmark ? 'good' : 'warn'}>{isBenchmark ? 'Retrospective benchmark' : 'Explainable heuristic'}</Badge>}
        description="Get a transparent recommendation among the six existing policies, with the features, criterion weights, alternatives, trade-offs and limitations that produced it. Retrospective mode selects from a matching benchmark on this scenario; otherwise a labelled explainable heuristic is used — never a black box, and never a trained model."
        actions={
          <>
            <button type="button" className="btn btn-secondary btn-sm" onClick={exportReport}>
              <Download size={13} /> Export recommendation
            </button>
            <button type="button" className="btn btn-ghost btn-sm" onClick={() => onNavigate?.('simulation')}>
              <FlaskConical size={13} /> Run a benchmark
            </button>
          </>
        }
      />

      <div className="mb-4 grid gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)]">
        <Panel title="Objective and constraints" subtitle="Choose what the recommendation should optimise. Service-quality guardrails are applied explicitly.">
          <SelectField
            label="Objective"
            value={objective}
            onChange={(v) => setObjective(v as RecommendationObjective)}
            options={OBJECTIVE_IDS.map((id) => ({ value: id, label: RECOMMENDATION_OBJECTIVES[id].label }))}
          />
          <p className="mt-2 text-[12px] leading-relaxed text-muted">{preset.description}</p>
          <div className="mt-3 rounded-lg border border-border bg-panel2 p-3">
            <div className="section-label mb-1.5">Objective criterion weights</div>
            <div className="flex flex-col gap-1.5">
              {r.criteria.map((c) => (
                <div key={c.key}>
                  <div className="flex items-center justify-between gap-2 text-[11.5px]">
                    <span className="text-muted">{c.label}</span>
                    <span className="tabular font-medium text-text">{(c.weight * 100).toFixed(0)}%</span>
                  </div>
                  <div className="mt-0.5 h-1.5 w-full overflow-hidden rounded-full bg-panel3">
                    <div className="h-full rounded-full bg-accent" style={{ width: `${Math.round(c.weight * 100)}%` }} />
                  </div>
                </div>
              ))}
            </div>
          </div>
          <div className="mt-3">
            <div className="section-label mb-1.5">Service-quality guardrails</div>
            <ul className="flex list-disc flex-col gap-1 pl-4 text-[11.5px] leading-relaxed text-muted">
              {r.constraints.slice(0, 3).map((c, i) => (
                <li key={i}>{c}</li>
              ))}
            </ul>
          </div>
          {!isBenchmark ? (
            <div className="mt-3">
              <div className="section-label mb-1.5">Why the heuristic is being used</div>
              <ul className="flex list-disc flex-col gap-1 pl-4 text-[11.5px] leading-relaxed text-muted">
                {r.benchmarkInapplicableReasons.map((x, i) => (
                  <li key={i}>{x}</li>
                ))}
              </ul>
              <button type="button" className="btn btn-secondary btn-sm mt-2.5" onClick={() => onNavigate?.('simulation')}>
                <FlaskConical size={13} /> Run a matching benchmark for measured selection
              </button>
            </div>
          ) : null}
        </Panel>

        <Panel title="Recommended policy" subtitle={r.modeLabel}>
          <div className="flex flex-wrap items-start justify-between gap-3">
            <div className="min-w-0">
              <div className="text-[11px] font-medium tracking-wide text-faint uppercase">Recommendation</div>
              <div className="mt-0.5 flex flex-wrap items-center gap-2 text-[22px] leading-tight font-semibold text-text">
                <Compass size={20} className="text-accentstrong" />
                {r.recommendedLabel}
              </div>
              <div className="mt-1 text-[12px] text-muted">
                {r.objectiveLabel} · {r.recommendedAlgorithm}
              </div>
            </div>
            <div className="flex flex-col items-end gap-1.5">
              <Badge tone={r.confidence === 'high' ? 'good' : r.confidence === 'moderate' ? 'accent' : 'warn'}>
                {r.confidence} confidence
              </Badge>
              {r.isTie ? <Badge tone="warn">Tie — {r.tiedWith.join(', ')}</Badge> : null}
              {r.noImprovement ? <Badge tone="warn">{isBenchmark ? 'No eligible mean cost reduction' : 'FCFS fallback'}</Badge> : null}
              {r.negativeSavingsFlag ? <Badge tone="bad">Negative savings</Badge> : null}
            </div>
          </div>
          <p className="mt-2 text-[12px] leading-relaxed text-muted">{r.confidenceReason}</p>
          <div className="mt-3 rounded-lg border border-border bg-panel2 p-3 text-[12.5px] leading-relaxed text-text">
            <div className="font-medium">{recommendationSavingsSummary(r, config.workload.currency)}</div>
            <div className="mt-0.5 text-[11.5px] text-faint">
              {isBenchmark
                ? 'Raw differences can reflect fewer completions. Check matched service before treating them as savings.'
                : 'Heuristic mode does not run simulations. Savings are not measured until you run a benchmark.'}
            </div>
          </div>
          <div className="mt-3">
            <div className="section-label mb-1.5">Why this recommendation</div>
            <ul className="flex list-disc flex-col gap-1.5 pl-4 text-[12px] leading-relaxed text-muted">
              {r.reasons.map((reason, i) => (
                <li key={i}>{reason}</li>
              ))}
            </ul>
          </div>
          <div className="mt-3 grid gap-2 sm:grid-cols-2">
            <StatRow label="Mode" value={r.retrospective ? 'A · Retrospective benchmark' : 'B · Predictive heuristic'} hint={r.retrospective ? 'Measured on this scenario' : 'Explicit rules, no simulation'} />
            <StatRow label="Benchmark seeds" value={r.benchmarkSeeds.length > 0 ? r.benchmarkSeeds.join(', ') : 'none'} />
            <StatRow label="Tolerance" value={`${(r.inputs.tolerance * 100).toFixed(1)} pp`} />
            <StatRow label="Tie epsilon" value={r.inputs.tieEpsilon.toFixed(3)} />
          </div>
        </Panel>
      </div>

      <div className="mb-4 grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="Policies evaluated" value={String(r.alternatives.length)} sub="Includes the FCFS baseline and retrospective search" provenance="simulated" />
        <Kpi label="Candidates eligible" value={`${r.alternatives.filter((a) => a.eligible).length} / ${r.alternatives.length}`} sub={isBenchmark ? 'Service-quality guardrail applied' : 'Heuristic mode: all candidates carry priors'} provenance="simulated" />
        <Kpi label="Recommended score" value={formatNumber(r.alternatives.find(a => a.algorithm === r.recommendedAlgorithm)?.score, 3)} sub={isBenchmark ? 'Min–max normalised criteria on the same benchmark' : 'Transparent affinity score (0–1)'} provenance="simulated" />
        <Kpi label="Tie / negative flags" value={`${r.isTie ? 'Tie' : 'No tie'} · ${!isBenchmark ? 'Unmeasured' : r.negativeSavingsFlag ? 'Negative' : 'Non-negative'}`} sub="Ties and negative savings are preserved, never hidden" provenance="simulated" />
      </div>

      <div className="grid gap-4 xl:grid-cols-2">
        <Panel title="Workload feature profile" subtitle="Extracted from the prepared deterministic scenario every candidate receives. These are the features the heuristic rules read.">
          <div className="flex flex-col gap-2">
            {r.featureList.map((f) => (
              <div key={f.key} className="rounded-lg border border-border bg-panel2 px-3 py-2">
                <div className="flex flex-wrap items-baseline justify-between gap-2">
                  <span className="text-[12px] font-medium text-text">{f.label}</span>
                  <span className="tabular text-[12px] text-accentstrong">{f.display}</span>
                </div>
                <p className="mt-0.5 text-[11px] leading-snug text-muted">{f.meaning}</p>
              </div>
            ))}
          </div>
        </Panel>

        <div className="flex flex-col gap-4">
          <Panel title="Candidate ranking" subtitle="Higher weighted score is better. Ineligible candidates never win; ties are reported.">
            <div className="overflow-x-auto rounded-lg border border-border">
              <table className="w-full min-w-[540px] border-collapse text-left">
                <thead>
                  <tr>
                    <th className="th">Rank</th>
                    <th className="th">Policy</th>
                    <th className="th text-right">Score</th>
                    <th className="th text-right">Eligibility</th>
                    <th className="th text-right">Mean saving</th>
                    <th className="th text-right">Seeds improved</th>
                    <th className="th text-right">On-time</th>
                  </tr>
                </thead>
                <tbody>
                  {r.alternatives.map((a) => (
                    <tr key={a.algorithm} className={a.algorithm === r.recommendedAlgorithm ? 'bg-accentsoft/50' : undefined}>
                      <td className="td tabular">#{a.rank}</td>
                      <td className="td">
                        <div className="flex flex-wrap items-center gap-1.5">
                          <span className="font-medium">{a.label}</span>
                          {a.algorithm === r.recommendedAlgorithm ? <Badge tone="accent">Recommended</Badge> : null}
                          {a.tieWithTop ? <Badge tone="warn">Tied</Badge> : null}
                        </div>
                        <div className="mt-0.5 text-[10.5px] text-faint">{a.algorithm}</div>
                      </td>
                      <td className="td tabular text-right">{a.score === null ? 'N/A' : a.score.toFixed(3)}</td>
                      <td className="td text-right">
                        {a.eligible ? <Badge tone="good">Eligible</Badge> : <Badge tone="bad">Excluded</Badge>}
                      </td>
                      <td className={`td tabular text-right ${a.benchmark ? (a.benchmark.negativeSavings ? 'text-bad' : a.benchmark.meanTotalCostSavings > 1e-12 ? 'text-good' : '') : 'text-faint'}`}>
                        {a.benchmark ? `${a.benchmark.meanTotalCostSavings.toFixed(4)} ± ${a.benchmark.savingsStd?.toFixed(4) ?? 'N/A'}` : 'Not simulated'}
                      </td>
                      <td className="td tabular text-right">{a.benchmark ? `${a.benchmark.seedsImproved}/${a.benchmark.seedsTotal}` : '—'}</td>
                      <td className="td tabular text-right">{a.benchmark ? formatPercent(a.benchmark.meanDeadlineCompliance) : '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
              {isBenchmark
                ? 'Savings are mean ± sample standard deviation across the benchmark seeds (illustrative estimates). Criterion scores are min–max normalised across the six candidates; identical outcomes produce identical normalised scores (ties shown).'
                : 'No simulations are run in heuristic mode: scores are transparent affinity priors and the mean-saving column reads “Not simulated”.'}
            </p>
          </Panel>

          {scoreChartData.length > 0 ? (
            <Panel title="Weighted scores by policy" subtitle="Scores range from 0 to 1. Excluded candidates cannot win. Scores have no currency units.">
              <SeriesChart
                data={scoreChartData}
                xKey="label"
                height={210}
                legend={false}
                valueFormatter={(v) => `${v.toFixed(3)} score`}
                yFormatter={(v) => v.toFixed(2)}
                series={[{ key: 'score', label: 'Weighted score', color: CHART.accent, kind: 'bar' }]}
              />
              <ChartNote>Bar labels use the first word of each policy name. Scores are relative to the chosen objective weights and are not expected savings.</ChartNote>
            </Panel>
          ) : null}
        </div>
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-2">
        <Panel title="Trade-offs and alternative candidates" subtitle="What you give up with the recommended policy, and when another candidate may be plausible.">
          <ul className="flex list-disc flex-col gap-1.5 pl-4 text-[12px] leading-relaxed text-muted">
            {r.tradeoffs.map((t, i) => (
              <li key={i}>{t}</li>
            ))}
          </ul>
          <div className="mt-4 flex flex-col gap-2">
            {r.alternatives.map((a) => (
              <div key={a.algorithm} className="rounded-lg border border-border bg-panel2 px-3 py-2">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="text-[12px] font-semibold text-text">
                    #{a.rank} {a.label}
                  </span>
                  {a.benchmark?.negativeSavings ? <Badge tone="bad">Negative mean savings</Badge> : null}
                  {!a.eligible ? <Badge tone="bad">Excluded by guardrail</Badge> : null}
                </div>
                <p className="mt-0.5 text-[11.5px] leading-relaxed text-muted">{a.summary}</p>
                {a.benchmark && a.benchmark.eligibilityIssues.length > 0 ? (
                  <p className="mt-1 text-[11px] leading-snug text-bad">{a.benchmark.eligibilityIssues.join(' ')}</p>
                ) : null}
              </div>
            ))}
          </div>
        </Panel>

        <Panel title="How this works, rules and limitations" subtitle="Method transparency for both recommendation modes.">
          <div className="flex items-start gap-2 rounded-lg border border-accent/30 bg-accentsoft px-3 py-2.5 text-[12px] leading-relaxed text-muted">
            <Layers size={15} className="mt-0.5 shrink-0 text-accentstrong" />
            <div>
              <div className="font-medium text-text">Mode A — Retrospective benchmark selection</div>
              Used only when an in-memory benchmark matches this experiment’s workload configuration, seed, events and task source. Candidate scores are computed
              from measured benchmark outcomes (savings, deadline protection, priority-weighted delay, utilisation, completion, compute), with a service-quality
              guardrail. This is retrospective evidence on synthetic seeded workloads, not a prediction.
            </div>
          </div>
          <div className="mt-2 flex items-start gap-2 rounded-lg border border-warn/35 bg-warn/8 px-3 py-2.5 text-[12px] leading-relaxed text-muted">
            <Scale size={15} className="mt-0.5 shrink-0 text-warn" />
            <div>
              <div className="font-medium text-text">Mode B — Explainable heuristic (not a trained model)</div>
              Used when no matching benchmark exists or imported task lists are present. Transparent hand-specified affinity rules score each policy from scenario
              features. It is a shortlist aid only — it does not report measured savings and cannot verify guardrails.
            </div>
          </div>
          <div className="mt-3">
            <div className="section-label mb-1.5">Heuristic rules</div>
            <ul className="flex list-disc flex-col gap-1 pl-4 text-[11.5px] leading-relaxed text-muted">
              {r.heuristicRules.map((rule, i) => (
                <li key={i}>{rule}</li>
              ))}
            </ul>
          </div>
          <div className="mt-3">
            <div className="section-label mb-1.5">Limitations</div>
            <ul className="flex list-disc flex-col gap-1 pl-4 text-[11.5px] leading-relaxed text-muted">
              {r.limitations.map((l, i) => (
                <li key={i}>{l}</li>
              ))}
            </ul>
          </div>
          <div className="mt-3 flex items-start gap-2 text-[11.5px] leading-relaxed text-faint">
            <ShieldCheck size={14} className="mt-0.5 shrink-0 text-cyan" />
            No complex algorithm is favoured by construction: multi-objective pays a lower compute criterion score and receives no bonus. Every policy remains available
            in the Simulation Lab and Workload Scheduler.
          </div>
        </Panel>
      </div>

      <div className="mt-4 flex items-start gap-2.5 rounded-xl border border-border bg-panel px-4 py-3 text-[12px] leading-relaxed text-muted">
        <AlertTriangle size={15} className="mt-0.5 shrink-0 text-warn" />
        <p>
          A recommendation is not a guarantee. Different seeds, prices, capacity shapes or failure events can change the ranking — run multi-seed benchmarks and
          inspect dispersion before adopting a policy. All figures are generated locally; no data leaves this browser tab.
        </p>
      </div>
    </div>
  );
}
