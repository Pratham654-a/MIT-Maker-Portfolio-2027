import { describe, expect, it } from 'vitest';
import {
  buildFinancialBreakEven,
  buildFinancialFairness,
  buildFinancialIntelligence,
  describeFinancialSummary,
  financialIntelligenceToCsv,
  sanitizePricingInput,
  type CostFigures,
} from '../src/engine/sensitivity';
import { DEFAULT_PRICING } from '../src/engine/finance';
import { DEFAULT_OBJECTIVE_WEIGHTS, prepareScenario, sanitizeEvents } from '../src/engine/scheduler/model';
import { DEFAULT_WORKLOAD_CONFIG, generateCapacity, generateWorkload, sanitizeConfig } from '../src/engine/workload';
import { buildComparisonReport } from '../src/engine/comparison';

function figures(patch: Partial<CostFigures>): CostFigures {
  const completedTasks = patch.completedTasks ?? 100;
  const totalEstimatedCost = patch.totalEstimatedCost ?? 12;
  const validatedOutputs = patch.validatedOutputs ?? completedTasks;
  return {
    prepaidFixedCost: 12,
    overflowTokens: 0,
    overflowCost: 0,
    totalEstimatedCost,
    consumedTokens: 150_000,
    completedTasks,
    taskCount: 100,
    costPerCompletedTask: completedTasks > 0 ? totalEstimatedCost / completedTasks : null,
    costPerMillionTokensProcessed: 12 / 0.15,
    capacityUtilization: 1,
    completionRate: completedTasks / 100,
    deadlineCompliance: 1,
    validatedOutputs,
    rejectedOutputs: 0,
    validationRejectionEvents: 0,
    rejectedOutputExpenditure: 0,
    costPerValidatedOutput: validatedOutputs > 0 ? totalEstimatedCost / validatedOutputs : null,
    validationMode: false,
    ...patch,
  };
}

describe('financial fairness and comparable service', () => {
  it('marks raw savings as like-for-like when completion and validation volumes match', () => {
    const base = figures({ totalEstimatedCost: 12, completedTasks: 90 });
    const opt = figures({ totalEstimatedCost: 10, completedTasks: 90 });
    const f = buildFinancialFairness(base, opt, 'USD');
    expect(f.comparableService).toBe(true);
    expect(f.rawSavingsEstablished).toBe(true);
    expect(f.completionGapTasks).toBe(0);
    expect(f.comparableServiceCost).toBe(10);
    expect(f.comparableServiceSaving).toBe(2);
    expect(f.headline).toMatch(/like-for-like/i);
  });

  it('states raw saving is not established when the candidate completes fewer tasks and gives comparable-service cost', () => {
    const base = figures({ totalEstimatedCost: 12, completedTasks: 100, validatedOutputs: 100 });
    const opt = figures({ totalEstimatedCost: 6, completedTasks: 80, validatedOutputs: 80 });
    const f = buildFinancialFairness(base, opt, 'USD');
    expect(f.comparableService).toBe(false);
    expect(f.rawSavingsEstablished).toBe(false);
    expect(f.completionGapTasks).toBe(-20);
    expect(f.validatedOutputGap).toBe(-20);
    // Candidate average cost per completed task = 6/80 = 0.075; scaled to 100 tasks = 7.5.
    expect(f.comparableServiceCost).toBeCloseTo(7.5, 12);
    expect(f.comparableServiceSaving).toBeCloseTo(4.5, 12);
    expect(f.headline).toMatch(/not established/i);
    expect(f.note).toMatch(/not established/i);
    expect(f.note).toMatch(/never counted as service/i);
  });

  it('handles differing validated outputs even when completed-task counts match', () => {
    const base = figures({ completedTasks: 100, validatedOutputs: 100 });
    const opt = figures({ completedTasks: 100, validatedOutputs: 95 });
    const f = buildFinancialFairness(base, opt);
    expect(f.comparableService).toBe(false);
    expect(f.validatedOutputGap).toBe(-5);
    expect(f.rawSavingsEstablished).toBe(false);
  });

  it('reports N/A comparable-service cost when no tasks completed in one run', () => {
    const base = figures({ totalEstimatedCost: 12, completedTasks: 100 });
    const opt = figures({ totalEstimatedCost: 12, completedTasks: 0 });
    const f = buildFinancialFairness(base, opt, 'USD');
    expect(f.comparableService).toBe(false);
    expect(f.comparableServiceCost).toBeNull();
    expect(f.comparableServiceSaving).toBeNull();
    expect(f.headline).toMatch(/not established/i);
  });
});

describe('break-even reference points', () => {
  it('computes unit-cost parity counts, monthly outlay break-even and overflow-price honesty', () => {
    const baseline = figures({ totalEstimatedCost: 12, completedTasks: 100, validatedOutputs: 100, overflowTokens: 50_000 });
    const optimised = figures({ totalEstimatedCost: 9, completedTasks: 100, validatedOutputs: 100, overflowTokens: 20_000 });
    const be = buildFinancialBreakEven({
      baseline,
      optimised,
      monthlyProjection: {
        runsPerMonth: 100,
        baselineCost: 1200,
        optimisedCost: 900,
        savings: 300,
        relativeSavings: 0.25,
        annualisedBaseline: 14400,
        annualisedOptimised: 10800,
        annualisedSavings: 3600,
        note: 'test',
      },
    });
    expect(be.monthlyOutlay).toBe(300);
    expect(be.annualOutlay).toBe(3600);
    // 9 / 0.12 = 75 tasks at candidate cost to match baseline cost per completed task.
    expect(be.tasksForUnitCostParity).toBeCloseTo(75, 12);
    expect(be.validatedOutputsForUnitCostParity).toBeCloseTo(75, 12);
    expect(be.overflowPricePerMillion).toBeNull();
    expect(be.note).toMatch(/advantage grows linearly/i);
  });

  it('returns null monthly outlay when there is no positive saving or projection', () => {
    const baseline = figures({ totalEstimatedCost: 9, overflowTokens: 20_000 });
    const optimised = figures({ totalEstimatedCost: 12, overflowTokens: 50_000 });
    const be = buildFinancialBreakEven({ baseline, optimised, monthlyProjection: null });
    expect(be.monthlyOutlay).toBeNull();
    expect(be.annualOutlay).toBeNull();
    expect(be.note).toMatch(/more expensive at every positive overflow price/i);
  });

  it('reports tie at every overflow price when overflow tokens match', () => {
    const a = figures({ overflowTokens: 10_000 });
    const be = buildFinancialBreakEven({ baseline: a, optimised: figures({ overflowTokens: 10_000 }) });
    expect(be.note).toMatch(/tie at every overflow price/i);
  });
});

describe('financial intelligence integration with validation simulation', () => {
  function buildFin(validationFailureRate: number, algorithm: 'pcads' | 'fcfs' = 'pcads') {
    const cfg = sanitizeConfig({
      ...DEFAULT_WORKLOAD_CONFIG,
      seed: 4242,
      taskCount: 120,
      periods: 8,
      totalCapacity: 250_000,
      validationFailureRate,
      validationRetryLimit: 2,
      validationRetryBackoff: 1,
    });
    const tasks = generateWorkload(cfg);
    const scenario = prepareScenario(cfg, generateCapacity(cfg), tasks, sanitizeEvents([], cfg.periods));
    return {
      scenario,
      fin: buildFinancialIntelligence({
        scenario,
        algorithm,
        weights: DEFAULT_OBJECTIVE_WEIGHTS,
        pricing: sanitizePricingInput({ ...DEFAULT_PRICING, overflowPricePerMillion: cfg.overflowPricePerMillion, prepaidFixedCost: cfg.prepaidFixedCost }),
        runsPerMonth: 100,
      }),
    };
  }

  it('includes validation/rejected-output line items when validation simulation is on', () => {
    const { fin } = buildFin(0.3);
    expect(fin.baseline.validationMode).toBe(true);
    expect(fin.optimised.validationMode).toBe(true);
    expect(fin.baseline.validationRejectionEvents).toBeGreaterThan(0);
    const events = fin.lineItems.find((l) => l.key === 'validationRejectionEvents');
    expect(events).toBeDefined();
    expect(events!.baseline).toBeGreaterThan(0);
    expect(events!.unit).toBe('count');
    const rejected = fin.lineItems.find((l) => l.key === 'rejectedOutputExpenditure');
    expect(rejected).toBeDefined();
    expect(rejected!.baseline).not.toBeNull();
    const perValidated = fin.lineItems.find((l) => l.key === 'costPerValidatedOutput');
    expect(perValidated).toBeDefined();
    expect(perValidated!.baseline).not.toBeNull();
    const sameCompletion = fin.baseline.completedTasks === fin.optimised.completedTasks;
    expect(fin.fairness.comparableService).toBe(sameCompletion);
    if (!sameCompletion) {
      expect(fin.fairness.rawSavingsEstablished).toBe(false);
      expect(fin.fairness.note).toMatch(/not established/i);
    }
    if (fin.fairness.comparableServiceSaving !== null) {
      expect(fin.fairness.comparableServiceSaving).toBeCloseTo(
        fin.baseline.totalEstimatedCost - fin.fairness.comparableServiceCost!,
        12,
      );
    }
    expect(fin.breakEven.monthlyOutlay).toBeGreaterThan(0);
    const csv = financialIntelligenceToCsv(fin);
    expect(csv).toContain('validation rejection events');
    expect(csv).toContain('Rejected-output expenditure');
    expect(csv).toContain('fairness');
    expect(csv).toContain('break-even');
    expect(csv).toContain('comparable service');
  });

  it('shows N/A validation line items when simulated validation is off', () => {
    const { fin } = buildFin(0);
    expect(fin.baseline.validationMode).toBe(false);
    const rejected = fin.lineItems.find((l) => l.key === 'rejectedOutputExpenditure')!;
    expect(rejected.baseline).toBeNull();
    expect(rejected.optimised).toBeNull();
    const perValidated = fin.lineItems.find((l) => l.key === 'costPerValidatedOutput')!;
    expect(perValidated.baseline).toBeNull();
    expect(perValidated.optimised).toBeNull();
  });

  it('describes like-for-like status in the summary and flags differing completion', () => {
    const fcfs = buildFin(0.15, 'fcfs');
    expect(fcfs.fin.fairness.comparableService).toBe(true);
    expect(describeFinancialSummary(fcfs.fin)).toMatch(/Like-for-like service volume/i);
    // The same validation-heavy scenario under PCADS genuinely differs in completion,
    // so its raw saving is flagged as not established rather than claimed as like-for-like.
    const pcads = buildFin(0.15, 'pcads');
    if (!pcads.fin.fairness.comparableService) {
      expect(describeFinancialSummary(pcads.fin)).toMatch(/NOT like-for-like/i);
    }
    const base = figures({ completedTasks: 100, totalEstimatedCost: 12 });
    const opt = figures({ completedTasks: 80, totalEstimatedCost: 8 });
    expect(buildFinancialFairness(base, opt).rawSavingsEstablished).toBe(false);
  });

  it('flags completion differences in comparison reports and CSV/text output', () => {
    // Build a comparison from the classroom example, where PCADS completion may differ from FCFS.
    const cfg = sanitizeConfig({
      ...DEFAULT_WORKLOAD_CONFIG,
      seed: 1010,
      taskCount: 40,
      periods: 4,
      bucketHours: 2,
      totalCapacity: 160_000,
      capacityDistribution: 'peak-weighted',
      peakPeriods: [1, 2],
      arrivalProfile: 'front-loaded',
      fixedUtilisation: 0.15,
      flexRatio: 0.55,
      urgentRatio: 0.1,
      minDeadlineBuckets: 0,
      maxDeadlineBuckets: 2,
      meanTokens: 2200,
      failureRate: 0,
      retryLimit: 0,
    });
    const tasks = generateWorkload(cfg);
    const scenario = prepareScenario(cfg, generateCapacity(cfg), tasks, []);
    const report = buildComparisonReport({ scenario, algorithm: 'pcads', weights: DEFAULT_OBJECTIVE_WEIGHTS });
    expect(report.fairness).toBeDefined();
    expect(report.fairness.completionGapTasks).toBe(report.rows.find((r) => r.key === 'completedTasks')!.optimised! - report.rows.find((r) => r.key === 'completedTasks')!.baseline!);
    expect(report.fairness.comparableCompletion).toBe(report.fairness.completionGapTasks === 0);
    if (!report.fairness.comparableCompletion) {
      expect(report.fairness.warning).toMatch(/not established as like-for-like/i);
    }
  });
});
