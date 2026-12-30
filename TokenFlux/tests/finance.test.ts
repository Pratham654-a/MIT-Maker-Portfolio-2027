import { describe, expect, it } from 'vitest';
import {
  DEFAULT_PRICING,
  PRICING_DISCLAIMER,
  combineSavings,
  compareCosts,
  computePromptSavings,
  formatMoney,
  formatPercent,
  formatSignedPercent,
  formatTokens,
  sanitizeCurrency,
} from '../src/engine/finance';
import type { Metrics } from '../src/engine/scheduler/model';

function metrics(patch: Partial<Metrics>): Metrics {
  const base: Metrics = {
    taskCount: 100,
    totalDemandTokens: 150_000,
    consumedTokens: 150_000,
    prepaidUsed: 100_000,
    overflowTokens: 50_000,
    unusedPrepaid: 0,
    totalPrepaidAvailable: 100_000,
    prepaidFixedCost: 12,
    overflowPricePerMillion: 9,
    overflowCost: 0.45,
    totalEstimatedCost: 12.45,
    capacityUtilization: 1,
    completionRate: 1,
    completedTasks: 100,
    onTimeCompleted: 100,
    deadlineViolations: 0,
    deadlineCompliance: 1,
    meanWaitingBuckets: 0.5,
    meanWaitingHours: 0.5,
    meanPriorityWeightedDelay: 0.5,
    retryTokens: 0,
    retryOverheadRatio: 0,
    totalFailures: 0,
    failedTasksEver: 0,
    recoveredTasks: 0,
    permanentlyFailedTasks: 0,
    deferredTasks: 0,
    failureRecoveryRate: null,
    failureAdditionalOverflowCost: 0,
    peakOverflowTokens: 25_000,
    peakUnusedPrepaid: 0,
    computeTimeMs: 1,
  };
  return { ...base, ...patch };
}

describe('cost intelligence', () => {
  it('does not double-count prepaid fixed cost and computes overflow savings dynamically', () => {
    const baseline = metrics({ overflowTokens: 50_000, overflowCost: 0.45, totalEstimatedCost: 12.45 });
    const candidate = metrics({ overflowTokens: 20_000, overflowCost: 0.18, totalEstimatedCost: 12.18, prepaidUsed: 100_000, unusedPrepaid: 0 });
    const c = compareCosts(baseline, candidate, 'USD');
    expect(c.avoidedOverflowExpenditure).toBeCloseTo(0.27, 12);
    expect(c.totalCostSavings).toBeCloseTo(0.27, 12);
    expect(c.baselineCost).toBeCloseTo(12.45, 12);
    expect(c.candidateCost).toBeCloseTo(12.18, 12);
    expect(c.relativeSavings).toBeCloseTo(0.27 / 12.45, 12);
    expect(c.negativeSavings).toBe(false);
    expect(c.overflowTokensReduced).toBe(30_000);
    expect(c.assumptions.join(' ')).toMatch(/not double-counted|not counted twice/);
    expect(c.assumptions.join(' ')).toMatch(/not as recoverable cash/);
  });

  it('preserves negative savings when a candidate performs worse', () => {
    const baseline = metrics({ overflowTokens: 10_000, overflowCost: 0.09, totalEstimatedCost: 12.09 });
    const candidate = metrics({ overflowTokens: 40_000, overflowCost: 0.36, totalEstimatedCost: 12.36 });
    const c = compareCosts(baseline, candidate);
    expect(c.totalCostSavings).toBeCloseTo(-0.27, 12);
    expect(c.avoidedOverflowExpenditure).toBeCloseTo(-0.27, 12);
    expect(c.negativeSavings).toBe(true);
    expect(c.relativeSavings).toBeLessThan(0);
  });

  it('returns N/A relative savings when the baseline estimated cost is zero', () => {
    const zero = metrics({ prepaidFixedCost: 0, overflowCost: 0, overflowTokens: 0, totalEstimatedCost: 0, overflowPricePerMillion: 0 });
    const c = compareCosts(zero, zero);
    expect(c.relativeSavings).toBeNull();
    expect(formatSignedPercent(c.relativeSavings)).toBe('N/A');
    expect(c.totalCostSavings).toBe(0);
    expect(c.negativeSavings).toBe(false);
  });

  it('reports utilisation improvement in percentage points', () => {
    const baseline = metrics({ prepaidUsed: 60_000, totalPrepaidAvailable: 100_000, capacityUtilization: 0.6 });
    const candidate = metrics({ prepaidUsed: 85_000, totalPrepaidAvailable: 100_000, capacityUtilization: 0.85 });
    const c = compareCosts(baseline, candidate);
    expect(c.utilizationImprovementPp).toBeCloseTo(25, 10);
  });

  it('computes prompt-layer savings only from measured token counts and the user price', () => {
    const s = computePromptSavings(1000, 700, 3, 'USD');
    expect(s.tokensSaved).toBe(300);
    expect(s.reductionFraction).toBeCloseTo(0.3, 12);
    expect(s.originalInputCost).toBeCloseTo(0.003, 12);
    expect(s.optimisedInputCost).toBeCloseTo(0.0021, 12);
    expect(s.estimatedInputSavings).toBeCloseTo(0.0009, 12);
    expect(s.notes.join(' ')).toMatch(/user assumption/);
    const noChange = computePromptSavings(500, 500, 3);
    expect(noChange.estimatedInputSavings).toBe(0);
    const empty = computePromptSavings(0, 0, 3);
    expect(empty.reductionFraction).toBeNull();
    const expanded = computePromptSavings(100, 150, 3);
    expect(expanded.tokensSaved).toBe(-50);
    expect(expanded.reductionFraction).toBe(-0.5);
    expect(expanded.estimatedInputSavings).toBeCloseTo(expanded.originalInputCost - expanded.optimisedInputCost, 12);
  });

  it('documents the double-counting caveat when combining layers', () => {
    const combined = combineSavings(0.002, 0.27);
    expect(combined.combinedEstimate).toBeNull();
    expect(combined).toMatchObject({ promptSavings: 0.002, schedulingSavings: 0.27 });
    expect(combined.caveat).toMatch(/double-count/);
    expect(PRICING_DISCLAIMER).toMatch(/not verified current provider rates/);
    expect(DEFAULT_PRICING.overflowPricePerMillion).toBeGreaterThan(0);
  });

  it('formats values and sanitizes currency labels', () => {
    expect(formatMoney(12.3456, 'USD')).toBe('USD 12.3456');
    expect(formatMoney(-0.5, 'EUR', 2)).toBe('-EUR 0.50');
    expect(formatMoney(null)).toBe('N/A');
    expect(formatPercent(0.42)).toBe('42.0%');
    expect(formatPercent(null)).toBe('N/A');
    expect(formatSignedPercent(-0.125)).toBe('-12.5%');
    expect(formatSignedPercent(0.1)).toBe('+10.0%');
    expect(formatTokens(2_400_000)).toBe('2.40M');
    expect(formatTokens(1500)).toBe('1.5K');
    expect(formatTokens(undefined)).toBe('N/A');
    expect(sanitizeCurrency('  US$<script>D  ')).not.toMatch(/[<>]/);
    expect(sanitizeCurrency('')).toBe('USD');
  });
});
