import { matchedService } from './finance';
import { runAlgorithm } from './scheduler/algorithms';
import { safeCsvCell } from './export';
import { algorithmInfo, type AlgorithmId, type Metrics, type ObjectiveWeights, type Scenario } from './scheduler/model';
import { formatMoney, formatNumber, formatPercent, formatSignedPercent, formatTokens } from './finance';
import { buildReproducibility, type ReproducibilityInfo } from './reproducibility';
import { APP_VERSION, ENGINE_VERSION } from './version';

export type ComparisonUnit = 'money' | 'tokens' | 'percent' | 'count' | 'buckets' | 'hours' | 'ratio';

export type ComparisonMetricKey =
  | 'totalEstimatedCost'
  | 'overflowCost'
  | 'prepaidFixedCost'
  | 'overflowTokens'
  | 'prepaidUsed'
  | 'unusedPrepaid'
  | 'consumedTokens'
  | 'capacityUtilization'
  | 'completionRate'
  | 'deadlineCompliance'
  | 'deadlineViolations'
  | 'completedTasks'
  | 'onTimeCompleted'
  | 'deferredTasks'
  | 'permanentlyFailedTasks'
  | 'totalFailures'
  | 'meanWaitingBuckets'
  | 'meanWaitingHours'
  | 'meanPriorityWeightedDelay'
  | 'retryTokens'
  | 'failureRecoveryRate';

interface MetricMeta {
  label: string;
  unit: ComparisonUnit;
  lowerIsBetter: boolean;
  /** Extract the metric from a Metrics object (null-safe). */
  pick: (m: Metrics) => number | null;
}

const id = (v: number): number => v;
const nullable = (v: number | null): number | null => (v !== null && Number.isFinite(v) ? v : null);

export const COMPARISON_METRICS: Record<ComparisonMetricKey, MetricMeta> = {
  totalEstimatedCost: { label: 'Total estimated cost', unit: 'money', lowerIsBetter: true, pick: (m) => m.totalEstimatedCost },
  overflowCost: { label: 'Overflow expenditure', unit: 'money', lowerIsBetter: true, pick: (m) => m.overflowCost },
  prepaidFixedCost: { label: 'Prepaid fixed cost', unit: 'money', lowerIsBetter: true, pick: (m) => m.prepaidFixedCost },
  overflowTokens: { label: 'Overflow tokens', unit: 'tokens', lowerIsBetter: true, pick: (m) => m.overflowTokens },
  prepaidUsed: { label: 'Prepaid tokens used', unit: 'tokens', lowerIsBetter: false, pick: (m) => m.prepaidUsed },
  unusedPrepaid: { label: 'Expired unused prepaid', unit: 'tokens', lowerIsBetter: true, pick: (m) => m.unusedPrepaid },
  consumedTokens: { label: 'Tokens processed (incl. retries)', unit: 'tokens', lowerIsBetter: true, pick: (m) => m.consumedTokens },
  capacityUtilization: { label: 'Prepaid capacity utilisation', unit: 'percent', lowerIsBetter: false, pick: (m) => m.capacityUtilization },
  completionRate: { label: 'Task completion rate', unit: 'percent', lowerIsBetter: false, pick: (m) => m.completionRate },
  deadlineCompliance: { label: 'On-time completion', unit: 'percent', lowerIsBetter: false, pick: (m) => m.deadlineCompliance },
  deadlineViolations: { label: 'Deadline violations', unit: 'count', lowerIsBetter: true, pick: (m) => m.deadlineViolations },
  completedTasks: { label: 'Completed tasks', unit: 'count', lowerIsBetter: false, pick: (m) => m.completedTasks },
  onTimeCompleted: { label: 'On-time completed tasks', unit: 'count', lowerIsBetter: false, pick: (m) => m.onTimeCompleted },
  deferredTasks: { label: 'Unfinished (deferred) tasks', unit: 'count', lowerIsBetter: true, pick: (m) => m.deferredTasks },
  permanentlyFailedTasks: { label: 'Permanently failed tasks', unit: 'count', lowerIsBetter: true, pick: (m) => m.permanentlyFailedTasks },
  totalFailures: { label: 'Failed attempts', unit: 'count', lowerIsBetter: true, pick: (m) => m.totalFailures },
  meanWaitingBuckets: { label: 'Mean waiting (buckets)', unit: 'buckets', lowerIsBetter: true, pick: (m) => nullable(m.meanWaitingBuckets) },
  meanWaitingHours: { label: 'Mean waiting (hours)', unit: 'hours', lowerIsBetter: true, pick: (m) => nullable(m.meanWaitingHours) },
  meanPriorityWeightedDelay: { label: 'Priority-weighted delay', unit: 'ratio', lowerIsBetter: true, pick: (m) => m.meanPriorityWeightedDelay },
  retryTokens: { label: 'Retry tokens consumed', unit: 'tokens', lowerIsBetter: true, pick: (m) => m.retryTokens },
  failureRecoveryRate: { label: 'Failure recovery rate', unit: 'percent', lowerIsBetter: false, pick: (m) => nullable(m.failureRecoveryRate) },
};

export const DEFAULT_COMPARISON_KEYS: ComparisonMetricKey[] = [
  'totalEstimatedCost',
  'overflowCost',
  'overflowTokens',
  'prepaidUsed',
  'unusedPrepaid',
  'capacityUtilization',
  'completionRate',
  'deadlineCompliance',
  'deadlineViolations',
  'completedTasks',
  'deferredTasks',
  'permanentlyFailedTasks',
  'meanWaitingBuckets',
  'retryTokens',
  'meanPriorityWeightedDelay',
];

export type ComparisonDirection = 'better' | 'worse' | 'same' | 'na';

export interface ComparisonRow {
  key: ComparisonMetricKey;
  label: string;
  unit: ComparisonUnit;
  lowerIsBetter: boolean;
  baseline: number | null;
  optimised: number | null;
  absoluteDiff: number | null;
  /** Relative change vs baseline as a fraction; null when baseline is zero/undefined. */
  percentDiff: number | null;
  direction: ComparisonDirection;
  /** Human-readable reason when undefined. */
  note?: string;
}

export interface ComparisonBucketRow {
  period: number;
  label: string;
  baselinePrepaidUsed: number;
  optimisedPrepaidUsed: number;
  baselineOverflow: number;
  optimisedOverflow: number;
  baselineUnused: number;
  optimisedUnused: number;
  baselineIncoming: number;
  optimisedIncoming: number;
  baselineAvailable: number;
  optimisedAvailable: number;
  baselineCumulativeCost: number;
  optimisedCumulativeCost: number;
}

export interface ComparisonSavings {
  /** Baseline estimated cost − optimised estimated cost (positive = cheaper). Negative values preserved. */
  totalCostSavings: number | null;
  relativeSavings: number | null;
  avoidedOverflowExpenditure: number | null;
  overflowTokensAvoided: number | null;
  negativeSavings: boolean;
  baselineCost: number | null;
  optimisedCost: number | null;
  /** Explains that the fixed prepaid cost is identical and never double-counted. */
  note: string;
}

export interface ComparisonReport {
  baselineAlgorithm: AlgorithmId;
  baselineLabel: string;
  optimisedAlgorithm: AlgorithmId;
  optimisedLabel: string;
  currency: string;
  rows: ComparisonRow[];
  rowLookup: Partial<Record<ComparisonMetricKey, ComparisonRow>>;
  savings: ComparisonSavings;
  utilisation: {
    baseline: number;
    optimised: number;
    improvementPp: number;
    /** Utilisation improvement is a modelled allocation change, not a cash refund. */
    note: string;
  };
  /** Fair-comparison check: raw savings are only like-for-like when completion matches. */
  fairness: ComparisonFairness;
  improved: string[];
  worse: string[];
  tradeoffs: string[];
  bindingConstraints: string[];
  overallVerdict: 'improved' | 'worsened' | 'mixed' | 'tied';
  buckets: ComparisonBucketRow[];
  caveats: string[];
  reproducible: ReproducibilityInfo;
  sameInputs: true;
}

const EPS = 1e-12;

function formatByUnit(value: number | null, unit: ComparisonUnit, currency: string): string {
  if (value === null || !Number.isFinite(value)) return 'N/A';
  switch (unit) {
    case 'money':
      return formatMoney(value, currency, 4);
    case 'tokens':
      return `${formatTokens(value)} tokens`;
    case 'percent':
      return formatPercent(value, 2);
    case 'count':
      return formatNumber(value, 2);
    case 'buckets':
      return `${formatNumber(value, 2)} buckets`;
    case 'hours':
      return `${formatNumber(value, 2)} h`;
    case 'ratio':
      return formatNumber(value, 3);
  }
}

export function formatComparisonValue(value: number | null, unit: ComparisonUnit, currency: string): string {
  return formatByUnit(value, unit, currency);
}

export function formatComparisonDelta(value: number | null, unit: ComparisonUnit, currency: string): string {
  if (value === null || !Number.isFinite(value)) return 'N/A';
  if (unit === 'percent') {
    // Percentage-point difference for rate metrics, shown explicitly as pp.
    const pp = value * 100;
    return `${pp > 0 ? '+' : ''}${pp.toFixed(2)} pp`;
  }
  const sign = value > 0 ? '+' : '';
  return `${sign}${formatByUnit(value, unit, currency)}`;
}

export function buildComparisonRow(
  key: ComparisonMetricKey,
  baselineMetrics: Metrics,
  optimisedMetrics: Metrics,
  _currency: string,
): ComparisonRow {
  const meta = COMPARISON_METRICS[key];
  const baseline = meta.pick(baselineMetrics);
  const optimised = meta.pick(optimisedMetrics);
  let absoluteDiff: number | null = null;
  let percentDiff: number | null = null;
  let direction: ComparisonDirection = 'na';
  let note: string | undefined;
  if (baseline === null || optimised === null) {
    note = 'Undefined for at least one run (for example no completed tasks or zero baseline).';
  } else {
    absoluteDiff = optimised - baseline;
    if (Math.abs(baseline) > EPS) percentDiff = absoluteDiff / Math.abs(baseline);
    else note = 'Relative change is undefined because the baseline value is zero.';
    if (Math.abs(absoluteDiff) <= EPS) direction = 'same';
    else direction = (meta.lowerIsBetter ? absoluteDiff < 0 : absoluteDiff > 0) ? 'better' : 'worse';
  }
  return { key, label: meta.label, unit: meta.unit, lowerIsBetter: meta.lowerIsBetter, baseline, optimised, absoluteDiff, percentDiff, direction, note };
}

export function buildComparisonRows(baselineMetrics: Metrics, optimisedMetrics: Metrics, currency: string, keys: ComparisonMetricKey[] = DEFAULT_COMPARISON_KEYS): ComparisonRow[] {
  return keys.map((k) => buildComparisonRow(k, baselineMetrics, optimisedMetrics, currency));
}

export interface ComparisonFairness {
  comparableService?: boolean;
  /** True when both runs completed the same number of tasks, making raw cost savings like-for-like. */
  comparableCompletion: boolean;
  completionGapTasks: number;
  baselineCostPerCompletedTask: number | null;
  optimisedCostPerCompletedTask: number | null;
  /** Non-null when completion differs; raw savings must not be presented as comparable-service savings. */
  warning: string | null;
}

export interface ComparisonMetricsSnapshot {
  rows: ComparisonRow[];
  rowLookup: Partial<Record<ComparisonMetricKey, ComparisonRow>>;
  savings: ComparisonSavings;
  utilisation: ComparisonReport['utilisation'];
  /** Completeness / fairness check for raw savings when completion differs. */
  fairness: ComparisonFairness;
  improved: string[];
  worse: string[];
  tradeoffs: string[];
  bindingConstraints: string[];
  overallVerdict: ComparisonReport['overallVerdict'];
  caveats: string[];
}

function rowValue(rows: Partial<Record<ComparisonMetricKey, ComparisonRow>>, key: ComparisonMetricKey, side: 'baseline' | 'optimised'): number | null {
  return rows[key]?.[side] ?? null;
}

/**
 * Compare two already-computed result snapshots on the same modelled workload assumptions.
 * Never clamps negative savings; zero denominators produce null relative changes.
 */
export function compareMetricsSnapshots(
  baseline: Metrics,
  optimised: Metrics,
  currency: string,
  options: { baselineAlgorithm?: AlgorithmId; optimisedAlgorithm?: AlgorithmId; keys?: ComparisonMetricKey[] } = {},
): ComparisonMetricsSnapshot {
  const rows = buildComparisonRows(baseline, optimised, currency, options.keys ?? DEFAULT_COMPARISON_KEYS);
  const rowLookup: Partial<Record<ComparisonMetricKey, ComparisonRow>> = {};
  for (const row of rows) rowLookup[row.key] = row;

  const baseCost = rowValue(rowLookup, 'totalEstimatedCost', 'baseline');
  const optCost = rowValue(rowLookup, 'totalEstimatedCost', 'optimised');
  const baseOverflowCost = rowValue(rowLookup, 'overflowCost', 'baseline');
  const optOverflowCost = rowValue(rowLookup, 'overflowCost', 'optimised');
  const baseOverflowTokens = rowValue(rowLookup, 'overflowTokens', 'baseline');
  const optOverflowTokens = rowValue(rowLookup, 'overflowTokens', 'optimised');
  const totalCostSavings = baseCost !== null && optCost !== null ? baseCost - optCost : null;
  const relativeSavings = baseCost !== null && baseCost > 0 && totalCostSavings !== null ? totalCostSavings / baseCost : null;
  const avoidedOverflowExpenditure = baseOverflowCost !== null && optOverflowCost !== null ? baseOverflowCost - optOverflowCost : null;
  const overflowTokensAvoided = baseOverflowTokens !== null && optOverflowTokens !== null ? baseOverflowTokens - optOverflowTokens : null;
  const savings: ComparisonSavings = {
    totalCostSavings,
    relativeSavings,
    avoidedOverflowExpenditure,
    overflowTokensAvoided,
    negativeSavings: totalCostSavings !== null && totalCostSavings < -EPS,
    baselineCost: baseCost,
    optimisedCost: optCost,
    note: 'Total estimated cost = prepaid fixed cost + overflow tokens × overflow price. Fixed prepaid cost is identical for both runs and is not double-counted; differences come from modelled overflow expenditure only. Avoided overflow is avoided future expenditure, not realised cash.',
  };

  const baseUtil = baseline.capacityUtilization;
  const optUtil = optimised.capacityUtilization;
  const utilisation = {
    baseline: baseUtil,
    optimised: optUtil,
    improvementPp: (optUtil - baseUtil) * 100,
    note: 'Utilisation is the share of effective prepaid capacity used. A higher value means less capacity expired unused; it is a modelled allocation change, not recoverable cash.',
  };

  const completionGapTasks = optimised.completedTasks - baseline.completedTasks;
  const comparableCompletion = completionGapTasks === 0;
  const baselineCostPerCompletedTask =
    baseline.completedTasks > 0 ? baseline.totalEstimatedCost / baseline.completedTasks : null;
  const optimisedCostPerCompletedTask =
    optimised.completedTasks > 0 ? optimised.totalEstimatedCost / optimised.completedTasks : null;
  const fairness: ComparisonFairness = {
    comparableCompletion,
    completionGapTasks,
    baselineCostPerCompletedTask,
    optimisedCostPerCompletedTask,
    warning: comparableCompletion && (baseline.completedTasks === 0 || baseline.onTimeCompleted !== optimised.onTimeCompleted ||
      baseline.validatedOutputs !== optimised.validatedOutputs || baseline.taskCount !== optimised.taskCount)
      ? 'Comparable service is not established. Check workload, on-time and accepted counts. Equal completion totals alone cannot establish equivalent service.'
      : comparableCompletion
      ? null
      : `Completion differs by ${Math.abs(completionGapTasks)} task(s) (${baseline.completedTasks} baseline vs ${optimised.completedTasks} candidate). Raw estimated cost savings are therefore not established as like-for-like; compare cost per completed task instead (${formatMoney(baselineCostPerCompletedTask, currency, 6)} vs ${formatMoney(optimisedCostPerCompletedTask, currency, 6)}).`,
  };

  const improved = rows.filter((r) => r.direction === 'better').map((r) => `${r.label} (${formatComparisonDelta(r.absoluteDiff, r.unit, currency)})`);
  const worse = rows.filter((r) => r.direction === 'worse').map((r) => `${r.label} (${formatComparisonDelta(r.absoluteDiff, r.unit, currency)})`);

  const tradeoffs: string[] = [];
  if (totalCostSavings !== null) {
    if (totalCostSavings > EPS) tradeoffs.push(`Estimated cost is lower by ${formatMoney(totalCostSavings, currency)} (${formatSignedPercent(relativeSavings)} relative to baseline).`);
    else if (totalCostSavings < -EPS) tradeoffs.push(`Estimated cost is higher by ${formatMoney(-totalCostSavings, currency)} (${formatSignedPercent(relativeSavings)}): this algorithm spends more than the baseline in this scenario.`);
    else tradeoffs.push('Estimated cost is tied with the baseline (difference rounds to zero).');
  } else {
    tradeoffs.push('Estimated cost difference is unavailable.');
  }
  const onTime = rowLookup.deadlineCompliance;
  if (onTime && onTime.direction !== 'same' && onTime.direction !== 'na') {
    tradeoffs.push(`On-time completion moves from ${formatPercent(onTime.baseline)} to ${formatPercent(onTime.optimised)} (${formatComparisonDelta(onTime.absoluteDiff, 'percent', currency)}).`);
  }
  const completion = rowLookup.completionRate;
  if (completion && completion.direction !== 'same' && completion.direction !== 'na') {
    tradeoffs.push(`Task completion moves from ${formatPercent(completion.baseline)} to ${formatPercent(completion.optimised)} (${formatComparisonDelta(completion.absoluteDiff, 'percent', currency)}).`);
  }
  if (fairness.warning) tradeoffs.push(fairness.warning);
  const waiting = rowLookup.meanWaitingBuckets;
  if (waiting && waiting.direction !== 'same' && waiting.direction !== 'na') {
    tradeoffs.push(`Mean wait moves from ${formatNumber(waiting.baseline, 2)} to ${formatNumber(waiting.optimised, 2)} buckets (${formatComparisonDelta(waiting.absoluteDiff, 'buckets', currency)}).`);
  }
  const unused = rowLookup.unusedPrepaid;
  if (unused && unused.direction === 'better') tradeoffs.push(`Expired unused prepaid capacity falls by ${formatTokens(unused.absoluteDiff !== null ? -unused.absoluteDiff : null)} tokens.`);

  const bindingConstraints: string[] = [];
  if (optimised.totalPrepaidAvailable <= 0) bindingConstraints.push('No usable prepaid capacity: every token must come from overflow or remain unprocessed.');
  else if (optimised.capacityUtilization >= 0.999) bindingConstraints.push('Prepaid capacity is effectively saturated in the modelled horizon.');
  if (optimised.unusedPrepaid > 0 && optimised.totalPrepaidAvailable > 0) bindingConstraints.push(`${formatPercent(optimised.unusedPrepaid / optimised.totalPrepaidAvailable)} of effective prepaid capacity expires unused (timing/arrival mismatch).`);
  if (optimised.overflowTokens > 0) bindingConstraints.push('Overflow allowance / deadline pressure drives overflow expenditure.');
  if (optimised.deferredTasks > 0 || optimised.permanentlyFailedTasks > 0) bindingConstraints.push('Horizon capacity and retry limits leave some tasks unfinished or failed.');
  if (optimised.totalFailures > 0) bindingConstraints.push(`Retries after ${optimised.totalFailures} failed attempt(s) re-consume tokens (retry overhead ${formatPercent(optimised.retryOverheadRatio)} of consumed tokens).`);
  if (optimised.capacityUtilization < 0.999 && optimised.overflowTokens === 0 && optimised.deferredTasks === 0) bindingConstraints.push('Task arrivals and deadlines fit inside effective prepaid capacity; no hard binding constraint dominates.');
  if (bindingConstraints.length === 0) bindingConstraints.push('No dominant binding constraint detected from the metrics.');

  let overallVerdict: ComparisonReport['overallVerdict'] = 'tied';
  const costBetter = totalCostSavings !== null && totalCostSavings > EPS;
  const costWorse = totalCostSavings !== null && totalCostSavings < -EPS;
  const hasWorse = rows.some((r) => r.direction === 'worse');
  const hasBetter = rows.some((r) => r.direction === 'better');
  if (costWorse || (hasWorse && !costBetter)) overallVerdict = 'worsened';
  else if (costBetter && !hasWorse) overallVerdict = 'improved';
  else if (costBetter && hasWorse) overallVerdict = 'mixed';
  else if (hasBetter && hasWorse) overallVerdict = 'mixed';
  else if (hasBetter) overallVerdict = 'improved';

  const caveats = [
    'Both runs share the identical prepared scenario, seed, capacity profile, failure events, deadlines, pricing and objective weights. Differences are caused by the scheduling policy only.',
    'Percent changes are N/A when the baseline value is zero. Rate metrics are compared in percentage points (pp).',
    'Simulated scheduling outcomes are deterministic model outputs, not measured production results. Costs are illustrative estimates.',
    'Raw expenditure can be lower because tasks remain unfinished. Check delivered service and deadline outcomes.',
    'Prompt-layer savings are computed separately from scheduling savings and are not combined here.',
  ];

  return { rows, rowLookup, savings, utilisation, fairness, improved, worse, tradeoffs, bindingConstraints, overallVerdict, caveats };
}

export interface BuildComparisonInput {
  scenario: Scenario;
  algorithm: AlgorithmId;
  weights: ObjectiveWeights;
  /** Optional label for reproducibility only. */
  scenarioName?: string;
  seed?: number;
  taskSource?: 'generated' | 'imported' | 'unknown';
}

/**
 * Run baseline FCFS and the candidate algorithm on the SAME prepared scenario and
 * return a full before/after comparison report including per-bucket chart series.
 */
export function buildComparisonReport(input: BuildComparisonInput): ComparisonReport {
  const { scenario, algorithm, weights } = input;
  const currency = scenario.config.currency;
  const baseline = runAlgorithm('fcfs', scenario, { includeDetails: false, includeOutcomes: true, weights });
  const optimised = algorithm === 'fcfs' ? baseline : runAlgorithm(algorithm, scenario, { includeDetails: false, includeOutcomes: true, weights });
  const snapshot = compareMetricsSnapshots(baseline.metrics, optimised.metrics, currency, {
    baselineAlgorithm: 'fcfs',
    optimisedAlgorithm: algorithm,
  });

  snapshot.fairness.comparableService = matchedService(baseline.taskOutcomes, optimised.taskOutcomes);
  if (!snapshot.fairness.comparableService && !snapshot.fairness.warning) {
    snapshot.fairness.warning = 'Task identities, acceptance or deadline outcomes differ. Only raw spend can be compared.';
    snapshot.tradeoffs.push(snapshot.fairness.warning);
    if (snapshot.overallVerdict === 'improved') snapshot.overallVerdict = 'mixed';
  }

  const buckets: ComparisonBucketRow[] = scenario.buckets.map((_, i) => {
    const b = baseline.buckets[i];
    const o = optimised.buckets[i];
    return {
      period: i,
      label: b?.label ?? o?.label ?? `B${i}`,
      baselinePrepaidUsed: b?.prepaidUsed ?? 0,
      optimisedPrepaidUsed: o?.prepaidUsed ?? 0,
      baselineOverflow: b?.overflowTokens ?? 0,
      optimisedOverflow: o?.overflowTokens ?? 0,
      baselineUnused: b?.unusedPrepaid ?? 0,
      optimisedUnused: o?.unusedPrepaid ?? 0,
      baselineIncoming: b?.incomingDemand ?? 0,
      optimisedIncoming: o?.incomingDemand ?? 0,
      baselineAvailable: b?.prepaidAvailable ?? 0,
      optimisedAvailable: o?.prepaidAvailable ?? 0,
      baselineCumulativeCost: (b?.cumulativeOverflowCost ?? 0) + scenario.config.prepaidFixedCost,
      optimisedCumulativeCost: (o?.cumulativeOverflowCost ?? 0) + scenario.config.prepaidFixedCost,
    };
  });

  return {
    baselineAlgorithm: 'fcfs',
    baselineLabel: algorithmInfo('fcfs').label,
    optimisedAlgorithm: algorithm,
    optimisedLabel: algorithmInfo(algorithm).label,
    currency,
    ...snapshot,
    buckets,
    sameInputs: true,
    reproducible: buildReproducibility({
      seed: input.seed ?? scenario.config.seed,
      algorithm,
      scenarioName: input.scenarioName ?? null,
      taskSource: input.taskSource ?? 'generated',
      taskCount: scenario.tasks.length,
      periods: scenario.config.periods,
      events: scenario.events,
      weights,
      pricing: {
        currency,
        inputPricePerMillion: 0,
        outputPricePerMillion: 0,
        overflowPricePerMillion: scenario.config.overflowPricePerMillion,
        prepaidFixedCost: scenario.config.prepaidFixedCost,
      },
    }),
  };
}

export function comparisonToCsv(report: ComparisonReport): string {
  const cell = (v: unknown): string => {
    if (typeof v === 'number') return Number.isFinite(v) ? String(v) : 'N/A';
    return `"${safeCsvCell(v).replace(/"/g, '""')}"`;
  };
  const lines: string[] = [];
  lines.push(['Section', 'Metric', 'Baseline', 'Optimised', 'Absolute difference', 'Relative difference'].map(cell).join(','));
  for (const r of report.rows) {
    lines.push(['metric', r.label, r.baseline ?? 'N/A', r.optimised ?? 'N/A', r.absoluteDiff ?? 'N/A', r.percentDiff ?? 'N/A'].map(cell).join(','));
  }
  for (const b of report.buckets) {
    lines.push(
      ['bucket', `${b.label} (period ${b.period})`, b.baselinePrepaidUsed, b.optimisedPrepaidUsed, b.optimisedPrepaidUsed - b.baselinePrepaidUsed, b.baselineOverflow - b.optimisedOverflow].map(cell).join(','),
    );
  }
  lines.push(['fairness', 'completion gap (candidate − baseline tasks)', report.fairness.completionGapTasks, '', '', ''].map(cell).join(','));
  lines.push(['fairness', 'matched service outcomes', report.fairness.warning ? 'not established' : 'yes', '', '', ''].map(cell).join(','));
  lines.push(['fairness', report.fairness.warning ?? 'Same completed-task volume in both runs.', '', '', '', ''].map(cell).join(','));
  lines.push(['reproducibility', `seed=${report.reproducible.seed ?? 'N/A'}; algorithm=${report.optimisedAlgorithm}; baseline=${report.baselineAlgorithm}; engine=${report.reproducible.engineVersion}; appVersion=${APP_VERSION}`].map(cell).join(','));
  return `${lines.join('\r\n')}\r\n`;
}

export function comparisonToText(report: ComparisonReport): string {
  const lines: string[] = [];
  lines.push(`TokenFlux ${APP_VERSION} — Before/After comparison report`);
  lines.push(`Engine: ${ENGINE_VERSION} · seed ${report.reproducible.seed ?? 'N/A'} · baseline ${report.baselineLabel} → candidate ${report.optimisedLabel}`);
  lines.push(`Generated: ${new Date().toISOString()}`);
  lines.push('');
  lines.push(`Total estimated cost: ${formatMoney(report.savings.baselineCost, report.currency)} → ${formatMoney(report.savings.optimisedCost, report.currency)}`);
  lines.push(`Saving vs baseline: ${formatMoney(report.savings.totalCostSavings, report.currency)} (${formatSignedPercent(report.savings.relativeSavings)})${report.savings.negativeSavings ? ' — NEGATIVE: candidate costs more' : ''}`);
  lines.push(`Prepaid utilisation: ${formatPercent(report.utilisation.baseline)} → ${formatPercent(report.utilisation.optimised)} (${report.utilisation.improvementPp >= 0 ? '+' : ''}${report.utilisation.improvementPp.toFixed(2)} pp)`);
  lines.push(`Fairness: ${report.fairness.warning ?? 'Service counts match. Task mix and actual output quality may differ.'}`);
  lines.push(`Overall verdict: ${report.overallVerdict}`);
  lines.push('');
  lines.push('Metric comparison:');
  for (const r of report.rows) {
    lines.push(`- ${r.label}: ${formatComparisonValue(r.baseline, r.unit, report.currency)} → ${formatComparisonValue(r.optimised, r.unit, report.currency)} · diff ${formatComparisonDelta(r.absoluteDiff, r.unit, report.currency)} · ${r.direction}`);
  }
  lines.push('');
  lines.push('Improved: ' + (report.improved.length ? report.improved.join('; ') : 'none'));
  lines.push('Worse: ' + (report.worse.length ? report.worse.join('; ') : 'none'));
  lines.push('');
  lines.push('Trade-offs:');
  for (const t of report.tradeoffs) lines.push(`- ${t}`);
  lines.push('Binding constraints:');
  for (const b of report.bindingConstraints) lines.push(`- ${b}`);
  lines.push('');
  lines.push('Caveats:');
  for (const c of report.caveats) lines.push(`- ${c}`);
  lines.push('');
  lines.push('Reproducibility: ' + report.reproducible.reproducibilityNote);
  lines.push('Developed by Pratham Patil · AI-assisted prototype');
  return lines.join('\n');
}

/** Tiny helper re-exported for dashboards. */
export function metricsId(v: number): number {
  return id(v);
}
