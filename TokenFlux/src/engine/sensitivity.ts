import { matchedService } from './finance';
import { generateCapacity, generateWorkload, sanitizeConfig, type Task, type WorkloadConfig } from './workload';
import {
  prepareScenario,
  type AlgorithmId,
  type Metrics,
  type ObjectiveWeights,
  type Scenario,
} from './scheduler/model';
import { runAlgorithm } from './scheduler/algorithms';
import { formatMoney, formatPercent, formatSignedPercent, sanitizeCurrency, type PricingConfig } from './finance';
import { APP_VERSION, ENGINE_VERSION } from './version';
import { safeCsvCell } from './export';

/** ---------------------------------------------------------------------------
 * Financial intelligence (illustrative, deterministic, pure)
 * --------------------------------------------------------------------------- */

export interface PromptFinanceStats {
  originalTokens: number;
  optimisedTokens: number;
  reductionFraction: number | null;
}

export interface FinancialInputs {
  scenario: Scenario;
  algorithm: AlgorithmId;
  weights: ObjectiveWeights;
  /** User-editable illustrative pricing assumptions. */
  pricing: PricingConfig;
  /** Optional prompt-layer token counts from the local tokenizer (never prompt text). */
  promptStats?: PromptFinanceStats | null;
  /** Optional linear monthly projection multiplier (estimated runs per month). */
  runsPerMonth?: number | null;
}

export interface CostFigures {
  prepaidFixedCost: number;
  overflowTokens: number;
  overflowCost: number;
  totalEstimatedCost: number;
  consumedTokens: number;
  completedTasks: number;
  taskCount: number;
  costPerCompletedTask: number | null;
  costPerMillionTokensProcessed: number | null;
  capacityUtilization: number;
  completionRate: number;
  deadlineCompliance: number;
  /** Outputs accepted by the simulated validation step (equals completed tasks). */
  validatedOutputs: number;
  /** Outputs rejected after exhausting simulated validation retries. */
  rejectedOutputs: number;
  validationRejectionEvents: number;
  rejectedOutputExpenditure: number;
  repeatAttemptExpenditure?: number;
  /** Total estimated cost divided by validated outputs; null when none validated. */
  costPerValidatedOutput: number | null;
  /** True when simulated validation retries were active in this run. */
  validationMode: boolean;
}

/** Comparability of a raw cost saving when the two runs deliver different service volumes. */
export interface FinancialFairness {
  /** True only when both runs completed the same number of tasks and accepted the same number of validated outputs. */
  comparableService: boolean;
  completionGapTasks: number;
  completionRateGap: number;
  validatedOutputGap: number;
  /** Raw total-cost saving is only a like-for-like saving when comparableService is true. */
  rawSavingsEstablished: boolean;
  /**
   * Cost of delivering the baseline's completed-task volume at the candidate's
   * own average cost per completed task (null when no like-for-like estimate is possible).
   * When completion differs this is the quality-matched comparison, not a forecast.
   */
  comparableServiceCost: number | null;
  /** Baseline total estimated cost minus comparableServiceCost (null when undefined). */
  comparableServiceSaving: number | null;
  headline: string;
  note: string;
}

/** Break-even reference points derived from the modelled run pair (illustrative, not forecasts). */
export interface FinancialBreakEven {
  /** Additional candidate-specific outlay per month that would fully consume a positive monthly saving; null when the saving is not positive. */
  monthlyOutlay: number | null;
  /** Annualised version of monthlyOutlay. */
  annualOutlay: number | null;
  /**
   * Number of completed tasks the candidate would need to deliver at its current
   * estimated cost to match the baseline's cost per completed task; null when undefined.
   */
  tasksForUnitCostParity: number | null;
  /** Validated outputs the candidate would need at its current estimated cost to match the baseline's cost per validated output. */
  validatedOutputsForUnitCostParity: number | null;
  /**
   * Positive overflow price at which raw total estimated cost ties. Because the
   * prepaid fixed fee is identical in both runs, the difference is linear in the
   * overflow price and only ties at zero or when overflow tokens are equal.
   */
  overflowPricePerMillion: number | null;
  note: string;
}

export interface FinancialLineItem {
  key: string;
  label: string;
  baseline: number | null;
  optimised: number | null;
  difference: number | null;
  unit: 'money' | 'per-task' | 'per-million' | 'percent' | 'ratio' | 'count';
  note: string;
}

export interface SensitivityPoint {
  label: string;
  value: number | string;
  patch: Partial<WorkloadConfig>;
  description: string;
  baselineCost: number;
  optimisedCost: number;
  totalSavings: number;
  relativeSavings: number | null;
  baselineOverflowTokens: number;
  optimisedOverflowTokens: number;
  baselineCompletionRate: number;
  optimisedCompletionRate: number;
  baselineDeadlineCompliance: number;
  optimisedDeadlineCompliance: number;
  utilisationDeltaPp: number;
  negativeSavings: boolean;
}

export interface SensitivityDimension {
  key: 'tokenDemand' | 'capacity' | 'overflowPrice' | 'flexibleProportion' | 'failureRate' | 'workloadConcentration';
  label: string;
  description: string;
  points: SensitivityPoint[];
  bestSavings: number;
  worstSavings: number;
  /** True when the direction of savings is not monotonic or a point turns negative. */
  nonMonotonicOrNegative: boolean;
}

export interface MonthlyProjection {
  runsPerMonth: number;
  baselineCost: number;
  optimisedCost: number;
  savings: number;
  relativeSavings: number | null;
  annualisedBaseline: number;
  annualisedOptimised: number;
  annualisedSavings: number;
  note: string;
}

export interface FinancialIntelligence {
  app: string;
  appVersion: string;
  engineVersion: string;
  currency: string;
  algorithm: AlgorithmId;
  pricing: PricingConfig;
  baseline: CostFigures;
  optimised: CostFigures;
  baselineAlgorithm: 'fcfs';
  savings: {
    absolute: number | null;
    relative: number | null;
    perCompletedTask: number | null;
    perMillionTokens: number | null;
    negative: boolean;
    note: string;
  };
  lineItems: FinancialLineItem[];
  prompt: {
    included: boolean;
    originalTokens: number | null;
    optimisedTokens: number | null;
    originalInputCost: number | null;
    optimisedInputCost: number | null;
    inputSavings: number | null;
    reductionFraction: number | null;
    outputTokensModeled: false;
    outputExpenditure: null;
    note: string;
  };
  sensitivity: SensitivityDimension[];
  monthlyProjection: MonthlyProjection | null;
  notes: string[];
  pricingDisclaimer: string;
  /** Completeness/fairness check for raw savings when completion differs. */
  fairness: FinancialFairness;
  /** Break-even reference points derived from the modelled run pair. */
  breakEven: FinancialBreakEven;
}

const EPS = 1e-12;

export function sanitizePricingInput(p: Partial<PricingConfig> | undefined, fallbackCurrency = 'USD'): PricingConfig {
  const n = (v: unknown, d: number): number => {
    const x = typeof v === 'number' ? v : Number(v);
    return Number.isFinite(x) ? Math.min(1e6, Math.max(0, x)) : d;
  };
  return {
    currency: sanitizeCurrency(typeof p?.currency === 'string' && p.currency ? p.currency : fallbackCurrency),
    inputPricePerMillion: n(p?.inputPricePerMillion, 3),
    outputPricePerMillion: n(p?.outputPricePerMillion, 15),
    overflowPricePerMillion: n(p?.overflowPricePerMillion, 9),
    prepaidFixedCost: n(p?.prepaidFixedCost, 12),
  };
}

function figuresFromMetrics(metrics: Metrics, pricing: PricingConfig): CostFigures {
  const overflowCost = metrics.overflowTokens * (pricing.overflowPricePerMillion / 1_000_000);
  const total = pricing.prepaidFixedCost + overflowCost;
  const validatedOutputs = metrics.validatedOutputs ?? metrics.completedTasks;
  const rejectedOutputs = metrics.rejectedOutputs ?? 0;
  return {
    prepaidFixedCost: pricing.prepaidFixedCost,
    overflowTokens: metrics.overflowTokens,
    overflowCost,
    totalEstimatedCost: total,
    consumedTokens: metrics.consumedTokens,
    completedTasks: metrics.completedTasks,
    taskCount: metrics.taskCount,
    costPerCompletedTask: metrics.completedTasks > 0 ? total / metrics.completedTasks : null,
    costPerMillionTokensProcessed: metrics.consumedTokens > 0 ? (total / metrics.consumedTokens) * 1_000_000 : null,
    capacityUtilization: metrics.capacityUtilization,
    completionRate: metrics.completionRate,
    deadlineCompliance: metrics.deadlineCompliance,
    validatedOutputs,
    rejectedOutputs,
    validationRejectionEvents: metrics.validationRejectionEvents ?? 0,
    repeatAttemptExpenditure: (metrics.repeatAttemptOverflowTokens ?? 0) * pricing.overflowPricePerMillion / 1e6,
    rejectedOutputExpenditure: (metrics.validationRejectedOverflowTokens ?? 0) * pricing.overflowPricePerMillion / 1e6,
    costPerValidatedOutput: validatedOutputs > 0 ? total / validatedOutputs : null,
    validationMode: Boolean(metrics.validationMode),
  };
}

/** Compare completion/validation volumes so a raw cost saving is never presented as like-for-like when service differs. */
export function buildFinancialFairness(
  baseline: Pick<CostFigures, 'totalEstimatedCost' | 'completedTasks' | 'validatedOutputs' | 'completionRate' | 'costPerCompletedTask'> & { deadlineCompliance?: number },
  optimised: Pick<CostFigures, 'totalEstimatedCost' | 'completedTasks' | 'validatedOutputs' | 'completionRate' | 'costPerCompletedTask'> & { deadlineCompliance?: number },
  currency = 'USD',
  identityMatch?: boolean,
): FinancialFairness {
  const completionGapTasks = optimised.completedTasks - baseline.completedTasks;
  const completionRateGap = optimised.completionRate - baseline.completionRate;
  const validatedOutputGap = optimised.validatedOutputs - baseline.validatedOutputs;
  const comparableService = identityMatch !== false && baseline.completedTasks > 0 && completionGapTasks === 0 && validatedOutputGap === 0 &&
    completionRateGap === 0 && baseline.deadlineCompliance === optimised.deadlineCompliance;
  const rawSavingsEstablished = comparableService;
  const comparableServiceCost =
    comparableService
      ? optimised.totalEstimatedCost
      : optimised.costPerCompletedTask !== null && baseline.completedTasks > 0
        ? optimised.costPerCompletedTask * baseline.completedTasks
        : null;
  const comparableServiceSaving =
    comparableServiceCost !== null ? baseline.totalEstimatedCost - comparableServiceCost : null;
  let headline: string;
  if (comparableService) {
    headline = identityMatch ? 'Accepted tasks and their on-time status match. Latency and output content can still differ.' : 'Service counts are like-for-like. Matching counts do not guarantee identical tasks or output quality.';
  } else if (completionGapTasks === 0) {
    headline = 'Like-for-like service is not established. Check task identities, acceptance and deadline outcomes.';
  } else if (comparableServiceCost !== null && comparableServiceSaving !== null) {
    const verb = completionGapTasks > 0 ? 'more' : 'fewer';
    headline = `Raw estimated saving is not established as like-for-like: the candidate completed ${Math.abs(completionGapTasks)} ${verb} task(s) than FCFS.`;
  } else {
    headline = 'Raw estimated saving is not established as like-for-like: the runs completed different numbers of tasks.';
  }
  const note =
    comparableService
      ? 'Completion and validated-output volumes match, so the raw total-cost difference compares equal service volumes.'
      : `Completed tasks ${baseline.completedTasks} → ${optimised.completedTasks}. Accepted outputs ${baseline.validatedOutputs} → ${optimised.validatedOutputs}. Comparable-service savings are not established. ${
          comparableServiceCost !== null && comparableServiceSaving !== null
            ? `Illustrative comparable-service cost: candidate average cost per completed task × baseline completed tasks = ${formatMoney(comparableServiceCost, currency, 6)} (vs baseline ${formatMoney(baseline.totalEstimatedCost, currency, 6)}), a difference of ${formatMoney(comparableServiceSaving, currency, 6)}. This scaling assumes the candidate's average cost per completed task would hold, which is not proven by the model.`
            : 'A comparable-service cost cannot be estimated because no tasks completed in at least one run.'
        } Unfinished, deferred or rejected work is never counted as service delivered.`;
  return {
    comparableService,
    completionGapTasks,
    completionRateGap,
    validatedOutputGap,
    rawSavingsEstablished,
    comparableServiceCost,
    comparableServiceSaving,
    headline,
    note,
  };
}

/** Break-even reference points that stay honest about the additive cost model. */
export function buildFinancialBreakEven(input: {
  baseline: Pick<CostFigures, 'totalEstimatedCost' | 'overflowTokens' | 'completedTasks' | 'validatedOutputs' | 'costPerCompletedTask' | 'costPerValidatedOutput'>;
  optimised: Pick<CostFigures, 'totalEstimatedCost' | 'overflowTokens' | 'completedTasks' | 'validatedOutputs' | 'costPerCompletedTask' | 'costPerValidatedOutput'>;
  monthlyProjection?: MonthlyProjection | null;
}): FinancialBreakEven {
  const { baseline, optimised } = input;
  const monthlySaving = input.monthlyProjection?.savings ?? null;
  const monthlyOutlay = monthlySaving !== null && monthlySaving > EPS ? monthlySaving : null;
  const tasksForUnitCostParity =
    baseline.costPerCompletedTask !== null && baseline.costPerCompletedTask > EPS
      ? optimised.totalEstimatedCost / baseline.costPerCompletedTask
      : null;
  const validatedOutputsForUnitCostParity =
    baseline.costPerValidatedOutput !== null && baseline.costPerValidatedOutput > EPS
      ? optimised.totalEstimatedCost / baseline.costPerValidatedOutput
      : null;
  // Total cost = fixed fee + overflow tokens × price/1e6. The fixed fee is identical, so
  // the cost difference is (B_overflow - O_overflow) × price/1e6 and never changes sign
  // for price > 0; it ties at price = 0 (or at every price when overflow is equal).
  const overflowPricePerMillion = null;
  const overflowEqual = baseline.overflowTokens === optimised.overflowTokens;
  const note = `Total estimated cost is linear in the overflow price with an identical fixed fee. ${
    overflowEqual
      ? 'Both runs use the same overflow tokens, so their estimated costs tie at every overflow price.'
      : optimised.overflowTokens < baseline.overflowTokens
        ? 'The candidate uses fewer overflow tokens, so its modelled cost advantage grows linearly from zero as the overflow price rises (break-even at a zero overflow price only).'
        : 'The candidate uses more overflow tokens, so it is more expensive at every positive overflow price (break-even at a zero overflow price only).'
  } Monthly break-even outlay is the modelled monthly saving: any candidate-specific monthly cost above it erases the modelled advantage. Unit-cost parity counts show how many tasks the candidate would need to deliver at its current estimated cost to match FCFS cost per completed / validated output.`;
  return {
    monthlyOutlay,
    annualOutlay: monthlyOutlay !== null ? monthlyOutlay * 12 : null,
    tasksForUnitCostParity,
    validatedOutputsForUnitCostParity,
    overflowPricePerMillion,
    note,
  };
}

function safeRatio(num: number | null, den: number | null): number | null {
  if (num === null || den === null) return null;
  if (Math.abs(den) <= EPS) return null;
  return num / den;
}

/** Linear monthly projection of modelled costs. Estimate only — not a forecast or invoice. */
export function projectMonthlyCosts(
  baselineCost: number,
  optimisedCost: number,
  runsPerMonth: number,
): MonthlyProjection {
  const runs = Number.isFinite(runsPerMonth) ? Math.max(0, runsPerMonth) : 0;
  const base = Number.isFinite(baselineCost) ? baselineCost * runs : 0;
  const opt = Number.isFinite(optimisedCost) ? optimisedCost * runs : 0;
  const savings = base - opt;
  return {
    runsPerMonth: runs,
    baselineCost: base,
    optimisedCost: opt,
    savings,
    relativeSavings: Math.abs(base) > EPS ? savings / base : null,
    annualisedBaseline: base * 12,
    annualisedOptimised: opt * 12,
    annualisedSavings: savings * 12,
    note: 'Linear projection only: assumes the same workload, pricing and deterministic outcome repeat runsPerMonth times. Illustrative estimate, not a forecast, quote or invoice. Fixed and overflow unit prices are assumed constant at scale.',
  };
}

function runPairForConfig(
  config: WorkloadConfig,
  tasks: Task[] | null,
  events: Scenario['events'],
  weights: ObjectiveWeights,
  pricing: PricingConfig,
  algorithm: AlgorithmId,
): { baselineMetrics: Metrics; optimisedMetrics: Metrics } {
  const cfg = sanitizeConfig(config);
  const taskList = tasks ? tasks : generateWorkload(cfg);
  const capacity = generateCapacity(cfg);
  const scenario = prepareScenario(cfg, capacity, taskList, events);
  const base = runAlgorithm('fcfs', scenario, { includeDetails: false, weights });
  const opt = algorithm === 'fcfs' ? base : runAlgorithm(algorithm, scenario, { includeDetails: false, weights });
  // Re-price overflow using the editable overflow price (same pricing for both runs).
  const reprice = (m: Metrics): Metrics => {
    const overflowCost = m.overflowTokens * (pricing.overflowPricePerMillion / 1_000_000);
    return { ...m, overflowCost, totalEstimatedCost: pricing.prepaidFixedCost + overflowCost };
  };
  return { baselineMetrics: reprice(base.metrics), optimisedMetrics: reprice(opt.metrics) };
}

function makePoint(
  label: string,
  value: number | string,
  patch: Partial<WorkloadConfig>,
  description: string,
  baseConfig: WorkloadConfig,
  tasks: Task[] | null,
  events: Scenario['events'],
  weights: ObjectiveWeights,
  pricing: PricingConfig,
  algorithm: AlgorithmId,
): SensitivityPoint {
  const cfg = sanitizeConfig({ ...baseConfig, ...patch });
  // Each point uses the same user pricing except when this dimension varies overflow price.
  const pointPricing: PricingConfig = {
    ...pricing,
    overflowPricePerMillion: patch.overflowPricePerMillion ?? pricing.overflowPricePerMillion,
    prepaidFixedCost: patch.prepaidFixedCost ?? pricing.prepaidFixedCost,
  };
  const { baselineMetrics: b, optimisedMetrics: o } = runPairForConfig(cfg, tasks, events, weights, pointPricing, algorithm);
  const totalSavings = b.totalEstimatedCost - o.totalEstimatedCost;
  return {
    label,
    value,
    patch: { ...patch },
    description,
    baselineCost: b.totalEstimatedCost,
    optimisedCost: o.totalEstimatedCost,
    totalSavings,
    relativeSavings: b.totalEstimatedCost > EPS ? totalSavings / b.totalEstimatedCost : null,
    baselineOverflowTokens: b.overflowTokens,
    optimisedOverflowTokens: o.overflowTokens,
    baselineCompletionRate: b.completionRate,
    optimisedCompletionRate: o.completionRate,
    baselineDeadlineCompliance: b.deadlineCompliance,
    optimisedDeadlineCompliance: o.deadlineCompliance,
    utilisationDeltaPp: (o.capacityUtilization - b.capacityUtilization) * 100,
    negativeSavings: totalSavings < -EPS,
  };
}

function dimensionFromPoints(
  key: SensitivityDimension['key'],
  label: string,
  description: string,
  points: SensitivityPoint[],
): SensitivityDimension {
  const savings = points.map((p) => p.totalSavings);
  const diffs = points.slice(1).map((p, i) => Math.sign(p.totalSavings - (points[i]?.totalSavings ?? 0)));
  const nonMonotonic = diffs.some((s, i) => i > 0 && s !== 0 && diffs[i - 1] !== 0 && s !== diffs[i - 1]);
  return {
    key,
    label,
    description,
    points,
    bestSavings: Math.max(...savings),
    worstSavings: Math.min(...savings),
    nonMonotonicOrNegative: nonMonotonic || points.some((p) => p.negativeSavings),
  };
}

/**
 * Build sensitivity dimensions around the base scenario. Each point changes ONE
 * assumption while keeping seed, events, weights, pricing and the algorithm pair fixed.
 */
export function runSensitivityAnalysis(input: {
  scenario: Scenario;
  algorithm: AlgorithmId;
  weights: ObjectiveWeights;
  pricing: PricingConfig;
  /** When supplied, identical imported tasks are reused for every point. */
  customTasks?: Task[] | null;
}): SensitivityDimension[] {
  const { scenario, algorithm, weights, pricing } = input;
  const baseCfg = scenario.config;
  const tasks = input.customTasks ?? null;
  const events = scenario.events;
  const P = Math.max(1, baseCfg.periods);
  const mk = (label: string, value: number | string, patch: Partial<WorkloadConfig>, description: string): SensitivityPoint =>
    makePoint(label, value, patch, description, baseCfg, tasks, events, weights, pricing, algorithm);

  // 1. Token demand (mean tokens per task).
  const demandDim = dimensionFromPoints(
    'tokenDemand',
    'Token demand',
    'Scales mean tokens per task (±25%); capacity, prices and seeds unchanged.',
    [
      mk('Low demand (−25%)', Math.round(baseCfg.meanTokens * 0.75), { meanTokens: Math.round(baseCfg.meanTokens * 0.75) }, 'Mean task size reduced 25%.'),
      mk('Base demand', baseCfg.meanTokens, { meanTokens: baseCfg.meanTokens }, 'Configured baseline mean task size.'),
      mk('High demand (+25%)', Math.round(baseCfg.meanTokens * 1.25), { meanTokens: Math.round(baseCfg.meanTokens * 1.25) }, 'Mean task size increased 25%.'),
    ],
  );

  // 2. Capacity.
  const capLow = Math.round(baseCfg.totalCapacity * 0.8);
  const capHigh = Math.round(baseCfg.totalCapacity * 1.2);
  const capacityDim = dimensionFromPoints(
    'capacity',
    'Prepaid capacity',
    'Scales total prepaid capacity (±20%); demand, prices and seeds unchanged.',
    [
      mk('Low capacity (−20%)', capLow, { totalCapacity: capLow }, 'Total prepaid capacity reduced 20%.'),
      mk('Base capacity', baseCfg.totalCapacity, { totalCapacity: baseCfg.totalCapacity }, 'Configured baseline capacity.'),
      mk('High capacity (+20%)', capHigh, { totalCapacity: capHigh }, 'Total prepaid capacity increased 20%.'),
    ],
  );

  // 3. Overflow price.
  const priceBase = pricing.overflowPricePerMillion;
  const priceLow = Math.max(0, priceBase * 0.5);
  const priceHigh = priceBase * 2;
  const priceDim = dimensionFromPoints(
    'overflowPrice',
    'Overflow price',
    'Reprices overflow tokens at 0.5×, 1× and 2× the configured overflow price for both runs.',
    [
      mk('0.5× overflow price', priceLow, { overflowPricePerMillion: priceLow }, 'Overflow price halved.'),
      mk('Base overflow price', priceBase, { overflowPricePerMillion: priceBase }, 'Configured overflow price.'),
      mk('2× overflow price', priceHigh, { overflowPricePerMillion: priceHigh }, 'Overflow price doubled.'),
    ],
  );

  // 4. Flexible proportion.
  const flexBase = baseCfg.flexRatio;
  const flexLow = Math.max(0, Math.round((flexBase - 0.15) * 100) / 100);
  const flexHigh = Math.min(1, Math.round((flexBase + 0.15) * 100) / 100);
  const flexDim = dimensionFromPoints(
    'flexibleProportion',
    'Flexible work share',
    'Changes the flexible-task ratio by ±0.15 (clamped to 0–1) with all else unchanged.',
    [
      mk('Less flexible (−0.15)', flexLow, { flexRatio: flexLow }, 'Fewer tasks are flexible.'),
      mk('Base flexibility', flexBase, { flexRatio: flexBase }, 'Configured flexible ratio.'),
      mk('More flexible (+0.15)', flexHigh, { flexRatio: flexHigh }, 'More tasks are flexible.'),
    ],
  );

  // 5. Failure rate.
  const failBase = baseCfg.failureRate;
  const failLow = failBase * 0.5;
  const failHigh = Math.min(1, failBase * 1.5 + 0.02);
  const failDim = dimensionFromPoints(
    'failureRate',
    'Failure rate',
    'Scales the base per-attempt failure rate (0.5×, 1×, 1.5× + 0.02, capped at 1).',
    [
      mk('Lower failures (0.5×)', failLow, { failureRate: failLow }, 'Per-attempt failure rate halved.'),
      mk('Base failures', failBase, { failureRate: failBase }, 'Configured failure rate.'),
      mk('Higher failures (1.5×)', failHigh, { failureRate: failHigh }, 'Per-attempt failure rate increased.'),
    ],
  );

  // 6. Workload concentration (arrival/capacity profile shape).
  const peak = Math.min(P - 1, Math.max(0, Math.floor(P * 0.35)));
  const concentrationDim = dimensionFromPoints(
    'workloadConcentration',
    'Workload concentration',
    'Changes how concentrated demand and capacity are across the horizon (uniform → base → peak-weighted with clustered peaks).',
    [
      mk('Uniform spread', 'uniform', { capacityDistribution: 'uniform', arrivalProfile: 'uniform', peakPeriods: [] }, 'Capacity and arrivals spread evenly across buckets.'),
      mk('Base concentration', baseCfg.capacityDistribution, { capacityDistribution: baseCfg.capacityDistribution, arrivalProfile: baseCfg.arrivalProfile, peakPeriods: baseCfg.peakPeriods }, 'Configured arrival and capacity profile.'),
      mk('Concentrated peaks', 'peak-weighted / front-loaded', { capacityDistribution: 'peak-weighted', arrivalProfile: 'front-loaded', peakPeriods: [peak, Math.min(P - 1, peak + 1)] }, 'Capacity peak-weighted and arrivals front-loaded with clustered peak buckets.'),
    ],
  );

  return [demandDim, capacityDim, priceDim, flexDim, failDim, concentrationDim];
}

/**
 * Build the financial intelligence block: baseline vs optimised expenditure,
 * unit economics, prompt-layer figures (kept separate, never combined), sensitivity
 * and optional monthly projection.
 */
export function buildFinancialIntelligence(input: FinancialInputs): FinancialIntelligence {
  const { scenario, algorithm, weights } = input;
  const currency = sanitizeCurrency(input.pricing.currency || scenario.config.currency);
  const pricing = sanitizePricingInput({ ...input.pricing, currency }, currency);
  const options = { includeDetails: false, includeOutcomes: true, weights };
  const baseRun = runAlgorithm('fcfs', scenario, options);
  const optRun = algorithm === 'fcfs' ? baseRun : runAlgorithm(algorithm, scenario, options);
  const baseline = figuresFromMetrics(baseRun.metrics, pricing);
  const optimised = figuresFromMetrics(optRun.metrics, pricing);

  const absolute = baseline.totalEstimatedCost - optimised.totalEstimatedCost;
  const relative = baseline.totalEstimatedCost > EPS ? absolute / baseline.totalEstimatedCost : null;
  const perTaskSavings =
    baseline.costPerCompletedTask !== null && optimised.costPerCompletedTask !== null
      ? baseline.costPerCompletedTask - optimised.costPerCompletedTask
      : null;
  const perMillionSavings =
    baseline.costPerMillionTokensProcessed !== null && optimised.costPerMillionTokensProcessed !== null
      ? baseline.costPerMillionTokensProcessed - optimised.costPerMillionTokensProcessed
      : null;

  const lineItems: FinancialLineItem[] = [
    {
      key: 'prepaidFixedCost',
      label: 'Prepaid fixed cost',
      baseline: baseline.prepaidFixedCost,
      optimised: optimised.prepaidFixedCost,
      difference: optimised.prepaidFixedCost - baseline.prepaidFixedCost,
      unit: 'money',
      note: 'Identical fixed fee for the prepaid capacity block in both runs.',
    },
    {
      key: 'overflowCost',
      label: 'Overflow expenditure',
      baseline: baseline.overflowCost,
      optimised: optimised.overflowCost,
      difference: optimised.overflowCost - baseline.overflowCost,
      unit: 'money',
      note: `Overflow tokens × ${formatMoney(pricing.overflowPricePerMillion, currency, 2)} per million tokens. Modelled expenditure, not an invoice.`,
    },
    {
      key: 'totalEstimatedCost',
      label: 'Total estimated cost',
      baseline: baseline.totalEstimatedCost,
      optimised: optimised.totalEstimatedCost,
      difference: optimised.totalEstimatedCost - baseline.totalEstimatedCost,
      unit: 'money',
      note: 'Prepaid fixed cost + overflow expenditure. Fixed cost is never counted twice.',
    },
    {
      key: 'costPerCompletedTask',
      label: 'Cost per completed task',
      baseline: baseline.costPerCompletedTask,
      optimised: optimised.costPerCompletedTask,
      difference: perTaskSavings !== null ? optimised.costPerCompletedTask! - baseline.costPerCompletedTask! : null,
      unit: 'per-task',
      note: 'Total estimated cost ÷ completed tasks. N/A when no tasks completed (zero-denominator safe).',
    },
    {
      key: 'costPerMillionTokens',
      label: 'Cost per million tokens processed',
      baseline: baseline.costPerMillionTokensProcessed,
      optimised: optimised.costPerMillionTokensProcessed,
      difference: perMillionSavings !== null ? optimised.costPerMillionTokensProcessed! - baseline.costPerMillionTokensProcessed! : null,
      unit: 'per-million',
      note: 'Total estimated cost ÷ consumed tokens (prepaid + overflow, including retries) × 1,000,000.',
    },
    {
      key: 'capacityUtilization',
      label: 'Prepaid capacity utilisation',
      baseline: baseline.capacityUtilization,
      optimised: optimised.capacityUtilization,
      difference: optimised.capacityUtilization - baseline.capacityUtilization,
      unit: 'percent',
      note: 'Share of effective prepaid capacity consumed. Allocation metric, not cash.',
    },
    {
      key: 'validationRejectionEvents',
      label: 'Simulated validation rejection events',
      baseline: baseline.validationRejectionEvents,
      optimised: optimised.validationRejectionEvents,
      difference: optimised.validationRejectionEvents - baseline.validationRejectionEvents,
      unit: 'count',
      note: 'Synthetic output-reliability roll only; 0 when validation simulation is off. Not the deterministic JSON validator.',
    },
    {
      key: 'repeatAttemptExpenditure',
      label: 'Overflow on repeat attempts',
      baseline: baseline.repeatAttemptExpenditure ?? 0,
      optimised: optimised.repeatAttemptExpenditure ?? 0,
      difference: (optimised.repeatAttemptExpenditure ?? 0) - (baseline.repeatAttemptExpenditure ?? 0),
      unit: 'money',
      note: 'Attempts after the first. Already included in overflow and may overlap rejected-output charges. Do not add these costs again.',
    },
    {
      key: 'rejectedOutputExpenditure',
      label: 'Rejected-output expenditure',
      baseline: baseline.validationMode ? baseline.rejectedOutputExpenditure : null,
      optimised: optimised.validationMode ? optimised.rejectedOutputExpenditure : null,
      difference:
        baseline.validationMode && optimised.validationMode
          ? optimised.rejectedOutputExpenditure - baseline.rejectedOutputExpenditure
          : null,
      unit: 'money',
      note: 'Modelled overflow expenditure on attempts whose simulated validation rejected the output. N/A when validation simulation is off.',
    },
    {
      key: 'costPerValidatedOutput',
      label: 'Cost per validated output',
      baseline: baseline.validationMode ? baseline.costPerValidatedOutput : null,
      optimised: optimised.validationMode ? optimised.costPerValidatedOutput : null,
      difference:
        baseline.validationMode && optimised.validationMode
          ? baseline.costPerValidatedOutput !== null && optimised.costPerValidatedOutput !== null
            ? optimised.costPerValidatedOutput - baseline.costPerValidatedOutput
            : null
          : null,
      unit: 'per-task',
      note: 'Total estimated cost ÷ validated outputs. N/A when no outputs validated or when validation simulation is off.',
    },
  ];

  // Prompt layer (never combined with scheduling savings).
  const promptStats = input.promptStats ?? null;
  const promptIncluded = promptStats !== null && promptStats.originalTokens > 0;
  const inputPrice = pricing.inputPricePerMillion / 1_000_000;
  const originalInputCost = promptIncluded ? promptStats.originalTokens * inputPrice : null;
  const optimisedInputCost = promptIncluded ? promptStats.optimisedTokens * inputPrice : null;
  const promptInputSavings = promptIncluded ? (promptStats.originalTokens - promptStats.optimisedTokens) * inputPrice : null;

  const sensitivity = runSensitivityAnalysis({ scenario, algorithm, weights, pricing, customTasks: null });
  const runsPerMonth = input.runsPerMonth ?? null;
  const monthlyProjection =
    runsPerMonth !== null && Number.isFinite(runsPerMonth) && runsPerMonth > 0
      ? projectMonthlyCosts(baseline.totalEstimatedCost, optimised.totalEstimatedCost, runsPerMonth)
      : null;

  const fairness = buildFinancialFairness(baseline, optimised, currency, matchedService(baseRun.taskOutcomes, optRun.taskOutcomes));
  if (monthlyProjection) monthlyProjection.note += ' Monthly and annual differences scale raw spend, including the fixed fee per run. ' + fairness.headline;
  const breakEven = buildFinancialBreakEven({ baseline, optimised, monthlyProjection });

  const notes = [
    'All financial values are illustrative estimates computed from user-editable prices and deterministic token counts. They are not provider invoices, quotes or guarantees.',
    'Scheduling expenditure = prepaid fixed fee + overflow tokens × overflow price. Input and output prices apply to prompt-layer token counts only and are shown separately.',
    'Prompt-layer savings and scheduling-layer savings are never added together here; doing so could double-count tokens that would have been compressed and were also overflow.',
    'Avoided overflow expenditure is future modelled spend that no longer occurs under the simulated policy; it is not realised cash. Expiring prepaid capacity is not a refundable credit.',
    'Zero-denominator cases (no completed tasks, no processed tokens, zero baseline cost) are reported as N/A rather than 0% or infinity.',
    'Sensitivity points regenerate synthetic workloads from the same seed with one assumption changed; imported task lists are replaced by generated workloads for perturbation analysis, which is stated in the documentation.',
    'A raw estimated-cost saving is only like-for-like when both runs complete the same tasks. When completion differs it is labelled not established and shown alongside a comparable-service cost per completed task.',
  ];

  return {
    app: 'TokenFlux',
    appVersion: APP_VERSION,
    engineVersion: ENGINE_VERSION,
    currency,
    algorithm,
    pricing,
    baseline,
    optimised,
    baselineAlgorithm: 'fcfs',
    savings: {
      absolute,
      relative,
      perCompletedTask: perTaskSavings,
      perMillionTokens: perMillionSavings,
      negative: absolute < -EPS,
      note: 'Baseline FCFS estimated cost − candidate estimated cost on the identical scenario. Negative values mean the candidate spends more.',
    },
    lineItems,
    prompt: {
      included: promptIncluded,
      originalTokens: promptStats?.originalTokens ?? null,
      optimisedTokens: promptStats?.optimisedTokens ?? null,
      originalInputCost: originalInputCost,
      optimisedInputCost: optimisedInputCost,
      inputSavings: promptInputSavings,
      reductionFraction: promptStats?.reductionFraction ?? null,
      outputTokensModeled: false,
      outputExpenditure: null,
      note: 'Prompt-layer figures use locally computed token counts × the editable input price. Output tokens are not modelled in the scheduler or the optimiser; output expenditure is shown as N/A and the output price is kept only as a user assumption. Not combined with scheduling savings.',
    },
    sensitivity,
    monthlyProjection,
    notes,
    pricingDisclaimer:
      'All prices are illustrative user-editable assumptions, not verified current provider rates. No pricing data is fetched from the internet.',
    fairness,
    breakEven,
  };
}

export function financialIntelligenceToCsv(fin: FinancialIntelligence): string {
  const cell = (v: unknown): string => {
    if (typeof v === 'number') return Number.isFinite(v) ? String(v) : 'N/A';
    if (v === null || v === undefined) return 'N/A';
    return `"${safeCsvCell(v).replace(/"/g, '""')}"`;
  };
  const lines: string[] = [];
  lines.push(['Section', 'Metric', 'Baseline', 'Optimised', 'Difference', 'Unit'].map(cell).join(','));
  for (const item of fin.lineItems) {
    lines.push(['line-item', item.label, item.baseline === null ? 'N/A' : item.baseline, item.optimised === null ? 'N/A' : item.optimised, item.difference === null ? 'N/A' : item.difference, item.unit].map(cell).join(','));
  }
  for (const dim of fin.sensitivity) {
    for (const p of dim.points) {
      lines.push(['sensitivity', `${dim.key}: ${p.label}`, p.baselineCost, p.optimisedCost, p.totalSavings, 'money'].map(cell).join(','));
    }
  }
  if (fin.monthlyProjection) {
    const m = fin.monthlyProjection;
    lines.push(['projection', `runs/month (${m.runsPerMonth})`, m.baselineCost, m.optimisedCost, m.savings, 'money'].map(cell).join(','));
  }
  lines.push(
    ['fairness', 'comparable service (matching task outcomes and on-time status)', fin.fairness.comparableService ? 'yes' : 'no', '', '', '']
      .map(cell)
      .join(','),
  );
  lines.push(
    ['fairness', 'completion gap (candidate − baseline tasks)', '', '', fin.fairness.completionGapTasks, 'count'].map(cell).join(','),
  );
  lines.push(
    [
      'fairness',
      'raw saving established as like-for-like',
      fin.fairness.rawSavingsEstablished ? 'yes' : 'not established',
      '',
      '',
      '',
    ]
      .map(cell)
      .join(','),
  );
  lines.push(
    [
      'fairness',
      'comparable-service cost (candidate unit cost × baseline tasks)',
      fin.baseline.totalEstimatedCost,
      fin.fairness.comparableServiceCost ?? 'N/A',
      fin.fairness.comparableServiceSaving ?? 'N/A',
      'money',
    ]
      .map(cell)
      .join(','),
  );
  lines.push(['fairness', fin.fairness.note, '', '', '', ''].map(cell).join(','));
  lines.push(
    ['break-even', 'monthly outlay before saving becomes zero', '', fin.breakEven.monthlyOutlay ?? 'N/A', '', 'money']
      .map(cell)
      .join(','),
  );
  lines.push(
    ['break-even', 'annual outlay before saving becomes zero', '', fin.breakEven.annualOutlay ?? 'N/A', '', 'money']
      .map(cell)
      .join(','),
  );
  lines.push(
    [
      'break-even',
      'completed tasks at candidate cost for unit-cost parity with FCFS',
      fin.baseline.completedTasks,
      fin.breakEven.tasksForUnitCostParity ?? 'N/A',
      '',
      'count',
    ]
      .map(cell)
      .join(','),
  );
  lines.push(
    [
      'break-even',
      'validated outputs at candidate cost for unit-cost parity with FCFS',
      fin.baseline.validatedOutputs,
      fin.breakEven.validatedOutputsForUnitCostParity ?? 'N/A',
      '',
      'count',
    ]
      .map(cell)
      .join(','),
  );
  lines.push(['break-even', fin.breakEven.note, '', '', '', ''].map(cell).join(','));
  lines.push(['note', fin.pricingDisclaimer, '', '', '', ''].map(cell).join(','));
  return `${lines.join('\r\n')}\r\n`;
}

export function describeFinancialSummary(fin: FinancialIntelligence): string {
  const base = formatMoney(fin.baseline.totalEstimatedCost, fin.currency, 4);
  const opt = formatMoney(fin.optimised.totalEstimatedCost, fin.currency, 4);
  const saving = formatMoney(fin.savings.absolute, fin.currency, 4);
  const rel = formatSignedPercent(fin.savings.relative);
  const util = `${formatPercent(fin.baseline.capacityUtilization)} → ${formatPercent(fin.optimised.capacityUtilization)}`;
  const fairness = fin.fairness.comparableService
    ? 'Like-for-like service volume.'
    : 'NOT like-for-like. Comparable-service savings are not established.';
  return `Estimated cost ${base} → ${opt}; raw saving ${saving} (${rel}); utilisation ${util}. ${fairness}`;
}

/** Re-exported helper used by the UI to avoid repeating zero-safe division. */
export function safeUnitCost(totalCost: number, units: number): number | null {
  return safeRatio(totalCost, units);
}
