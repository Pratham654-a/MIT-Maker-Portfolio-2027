import { roundTo } from './rng';
import type { Metrics, TaskOutcome } from './scheduler/model';

/** Runs over one prepared scenario return outcomes in input order. Fail closed
 * for absent details, empty service or a different task/acceptance/deadline set. */
export function matchedService(a?: TaskOutcome[], b?: TaskOutcome[]): boolean {
  if (!a || !b || a.length !== b.length || !a.some(x => x.validated)) return false;
  return a.every((x, i) => {
    const y = b[i]!;
    return x.id === y.id && x.index === y.index && x.tokens === y.tokens && x.priority === y.priority &&
      x.arrivalTime === y.arrivalTime && x.deadline === y.deadline && x.status === y.status &&
      x.validated === y.validated && x.rejected === y.rejected && x.onTime === y.onTime;
  });
}

export interface PricingConfig {
  currency: string;
  inputPricePerMillion: number;
  outputPricePerMillion: number;
  overflowPricePerMillion: number;
  prepaidFixedCost: number;
}

export const DEFAULT_PRICING: PricingConfig = {
  currency: 'USD',
  inputPricePerMillion: 3.0,
  outputPricePerMillion: 15.0,
  overflowPricePerMillion: 9.0,
  prepaidFixedCost: 12.0,
};

export const PRICING_DISCLAIMER =
  'All prices are illustrative user-editable assumptions, not verified current provider rates. No pricing data is fetched from the internet.';

export interface PromptSavings {
  originalTokens: number;
  optimisedTokens: number;
  tokensSaved: number;
  reductionFraction: number | null;
  originalInputCost: number;
  optimisedInputCost: number;
  estimatedInputSavings: number;
  notes: string[];
}

/** Prompt-layer savings: token reduction × user-supplied input price. Independent of scheduling. */
export function computePromptSavings(originalTokens: number, optimisedTokens: number, inputPricePerMillion: number, currency = 'USD'): PromptSavings {
  const saved = Math.max(0, originalTokens) - Math.max(0, optimisedTokens);
  const reduction = originalTokens > 0 ? saved / originalTokens : null;
  const price = Math.max(0, inputPricePerMillion) / 1_000_000;
  const originalCost = Math.max(0, originalTokens) * price;
  const optimisedCost = Math.max(0, optimisedTokens) * price;
  return {
    originalTokens,
    optimisedTokens,
    tokensSaved: saved,
    reductionFraction: reduction,
    originalInputCost: originalCost,
    optimisedInputCost: optimisedCost,
    estimatedInputSavings: saved * price,
    notes: [
      `Estimated using ${currency} ${inputPricePerMillion} per million input tokens (user assumption).`,
      'Only input-token savings are estimated. Output tokens, retries and latency effects are not included.',
      'If the optimised prompt removes content the model needed, quality may drop; this calculation assumes the optimised prompt is still adequate.',
    ],
  };
}

export interface CostComparison {
  baselineCost: number;
  candidateCost: number;
  avoidedOverflowExpenditure: number;
  totalCostSavings: number;
  relativeSavings: number | null;
  utilizationBaseline: number;
  utilizationCandidate: number;
  utilizationImprovementPp: number;
  overflowTokensReduced: number;
  negativeSavings: boolean;
  assumptions: string[];
}

/**
 * Scheduling-layer savings of a candidate algorithm versus the FCFS baseline.
 * Fixed prepaid cost is identical for both algorithms, so it is never counted twice;
 * only the overflow difference changes the total. Negative savings are preserved.
 */
export function compareCosts(baseline: Metrics, candidate: Metrics, currency = 'USD'): CostComparison {
  const avoided = baseline.overflowCost - candidate.overflowCost;
  const totalSavings = baseline.totalEstimatedCost - candidate.totalEstimatedCost;
  const relative = baseline.totalEstimatedCost > 0 ? totalSavings / baseline.totalEstimatedCost : null;
  return {
    baselineCost: baseline.totalEstimatedCost,
    candidateCost: candidate.totalEstimatedCost,
    avoidedOverflowExpenditure: avoided,
    totalCostSavings: totalSavings,
    relativeSavings: relative,
    utilizationBaseline: baseline.capacityUtilization,
    utilizationCandidate: candidate.capacityUtilization,
    utilizationImprovementPp: (candidate.capacityUtilization - baseline.capacityUtilization) * 100,
    overflowTokensReduced: baseline.overflowTokens - candidate.overflowTokens,
    negativeSavings: totalSavings < -1e-12,
    assumptions: [
      `Estimated cost = prepaid fixed cost + overflow tokens × overflow price (${currency}). The prepaid fixed cost is the same for both algorithms and is not double-counted.`,
      'Unused prepaid capacity is treated as expired value, not as recoverable cash. Avoided overflow is an avoided future expenditure, not realised revenue.',
      'Percentages are undefined (N/A) when the baseline estimated cost is zero.',
    ],
  };
}

export interface CombinedSavings {
  promptSavings: number;
  schedulingSavings: number;
  combinedEstimate: null;
  caveat: string;
}

/** No joint counterfactual is available. Preserve each signed amount separately. */
export function combineSavings(promptSavings: number, schedulingSavings: number): CombinedSavings {
  return {
    promptSavings,
    schedulingSavings,
    combinedEstimate: null,
    caveat:
      'No combined estimate. Prompt compression is measured on a separate prompt-level calculation and scheduling savings on the un-compressed simulated workload. If the same overflow tokens were compressed, adding both would double-count part of the benefit.',
  };
}

export function formatMoney(value: number | null | undefined, currency = 'USD', digits = 4): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  const abs = Math.abs(value);
  const d = abs > 0 && abs < 0.01 ? Math.max(digits, 6) : digits;
  return `${value < 0 ? '-' : ''}${currency} ${abs.toFixed(d)}`;
}

export function formatMoneyFixed(value: number | null | undefined, currency = 'USD', digits = 2): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  return `${value < 0 ? '-' : ''}${currency} ${Math.abs(value).toFixed(digits)}`;
}

export function formatPercent(fraction: number | null | undefined, digits = 1): string {
  if (fraction === null || fraction === undefined || !Number.isFinite(fraction)) return 'N/A';
  return `${(fraction * 100).toFixed(digits)}%`;
}

export function formatSignedPercent(fraction: number | null | undefined, digits = 1): string {
  if (fraction === null || fraction === undefined || !Number.isFinite(fraction)) return 'N/A';
  const v = fraction * 100;
  return `${v > 0 ? '+' : ''}${v.toFixed(digits)}%`;
}

export function formatTokens(value: number | null | undefined): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  const abs = Math.abs(value);
  if (abs >= 1e9) return `${(value / 1e9).toFixed(2)}B`;
  if (abs >= 1e6) return `${(value / 1e6).toFixed(2)}M`;
  if (abs >= 1e3) return `${(value / 1e3).toFixed(1)}K`;
  return Math.round(value).toLocaleString('en-US');
}

export function formatInt(value: number | null | undefined): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  return Math.round(value).toLocaleString('en-US');
}

export function formatNumber(value: number | null | undefined, digits = 2): string {
  if (value === null || value === undefined || !Number.isFinite(value)) return 'N/A';
  return roundTo(value, digits).toFixed(digits);
}

export function sanitizeCurrency(label: string): string {
  const cleaned = label.replace(/[^A-Za-z0-9₹$€£¥.\- ]/g, '').trim().slice(0, 8);
  return cleaned || 'USD';
}
