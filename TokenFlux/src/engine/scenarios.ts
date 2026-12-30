import { DEFAULT_OBJECTIVE_WEIGHTS, type FailureEvent, type ObjectiveWeights } from './scheduler/model';
import { DEFAULT_WORKLOAD_CONFIG, sanitizeConfig, type WorkloadConfig } from './workload';

export interface ExperimentConfig {
  name: string;
  workload: WorkloadConfig;
  events: FailureEvent[];
  weights: ObjectiveWeights;
}

export interface ScenarioPreset {
  id: string;
  name: string;
  tagline: string;
  description: string;
  configPatch: Partial<WorkloadConfig>;
  events: FailureEvent[];
  weights: Partial<ObjectiveWeights>;
}

export const SCENARIO_PRESETS: ScenarioPreset[] = [
  {
    id: 'standard-enterprise',
    name: 'Standard enterprise workload',
    tagline: 'Mixed demand · moderate urgency',
    description:
      'Baseline research scenario: 1,000 mixed tasks arriving around a mid-day peak, 12 hourly buckets, peak-weighted prepaid capacity and 12% urgent work.',
    configPatch: {},
    events: [],
    weights: {},
  },
  {
    id: 'expiring-prepay',
    name: 'Expiring prepaid capacity',
    tagline: 'Capacity early · demand late',
    description:
      'Prepaid capacity is front-loaded while demand arrives later. Early capacity expires unused and late flexible work risks expensive overflow.',
    configPatch: {
      seed: 4101,
      capacityDistribution: 'front-loaded',
      arrivalProfile: 'back-loaded',
      peakPeriods: [],
      flexRatio: 0.35,
      urgentRatio: 0.15,
    },
    events: [],
    weights: {},
  },
  {
    id: 'demand-spike',
    name: 'Sudden demand spike',
    tagline: 'Mid-horizon token surge',
    description: 'A deterministic demand-spike event inflates token demand of tasks arriving in bucket 4 by 80%, while capacity stays unchanged.',
    configPatch: { seed: 5150, peakPeriods: [4, 5] },
    events: [{ id: 'spike-1', type: 'demand-spike', startPeriod: 4, endPeriod: 4, magnitude: 0.8, label: 'Unexpected demand spike' }],
    weights: {},
  },
  {
    id: 'urgent-emergency',
    name: 'High-priority emergency workload',
    tagline: '30% urgent · tight windows',
    description: 'A high share of urgent, non-flexible tasks with short deadlines. Tests whether the scheduler protects priority work without overspending on overflow.',
    configPatch: { seed: 6201, urgentRatio: 0.3, flexRatio: 0.3, minDeadlineBuckets: 0, maxDeadlineBuckets: 3 },
    events: [],
    weights: {},
  },
  {
    id: 'resource-constrained',
    name: 'Resource-constrained environment',
    tagline: 'Low capacity · outage window',
    description: 'Total prepaid capacity is reduced to 1.6M tokens with 30% fixed utilisation and a capacity-reduction event removing 35% of available capacity in buckets 3–5.',
    configPatch: {
      seed: 7300,
      periods: 10,
      totalCapacity: 1_600_000,
      meanTokens: 1700,
      fixedUtilisation: 0.3,
      peakPeriods: [2, 3],
    },
    events: [{ id: 'cap-red-1', type: 'capacity-reduction', startPeriod: 3, endPeriod: 5, magnitude: 0.35, label: 'Provider capacity reduction' }],
    weights: {},
  },
  {
    id: 'high-failure',
    name: 'High failure-rate environment',
    tagline: '22% failures · 3 retries',
    description: 'Elevated per-attempt failure rate with three retries and a temporary-failure window. Shows retry token overhead, recovery rate and failure-aware cost.',
    configPatch: { seed: 8400, failureRate: 0.22, retryLimit: 3 },
    events: [{ id: 'temp-fail-1', type: 'temporary-failure', startPeriod: 3, endPeriod: 6, magnitude: 0.25, label: 'Temporary execution failures' }],
    weights: {},
  },
  {
    id: 'overnight-batch',
    name: 'Overnight batch processing',
    tagline: 'Flexible · back-loaded capacity',
    description: 'Mostly flexible batch work arriving early with generous deadlines, back-loaded prepaid capacity and low urgency. Ideal for deferral-aware scheduling.',
    configPatch: {
      seed: 9500,
      periods: 10,
      totalCapacity: 2_900_000,
      capacityDistribution: 'back-loaded',
      peakPeriods: [6, 7],
      arrivalProfile: 'front-loaded',
      fixedUtilisation: 0.15,
      flexRatio: 0.75,
      urgentRatio: 0.05,
      minDeadlineBuckets: 2,
      maxDeadlineBuckets: 6,
      meanTokens: 1900,
      failureRate: 0.03,
      overflowPricePerMillion: 7,
    },
    events: [],
    weights: {},
  },
  {
    id: 'four-period-classroom',
    name: 'Four-period classroom example',
    tagline: 'Four buckets - hand-checkable teaching case',
    description:
      'A small four-bucket, 40-task scenario designed for hand verification and live explanation. Low demand, one mid-horizon peak and simple deadlines make it easy to trace which task runs in which bucket.',
    configPatch: {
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
      overflowPricePerMillion: 9,
    },
    events: [],
    weights: {},
  },
  {
    id: 'validation-retry-heavy',
    name: 'Validation-heavy output retries',
    tagline: '25% synthetic validation rejections - 2 retries',
    description:
      'Simulated output validation rejects about 25% of execution-successful outputs, each rejection consuming its tokens again after backoff. Demonstrates validation-aware retry cost and PCADS retry traces (simulation only, not the deterministic JSON validator).',
    configPatch: {
      seed: 1120,
      periods: 12,
      failureRate: 0.04,
      retryLimit: 2,
      validationFailureRate: 0.25,
      validationRetryLimit: 2,
      validationRetryBackoff: 1,
      flexRatio: 0.5,
      urgentRatio: 0.12,
    },
    events: [],
    weights: {},
  },
  {
    id: 'multi-region-peaks',
    name: 'Multi-region double peak',
    tagline: 'Two peak clusters - 16 buckets',
    description:
      'A 16-bucket horizon with two separate peak clusters where both capacity and arrivals cluster. Tests whether a policy can reuse prepaid capacity across peaks without pushing flexible work into expensive overflow.',
    configPatch: {
      seed: 1230,
      taskCount: 1400,
      periods: 16,
      totalCapacity: 4_200_000,
      capacityDistribution: 'peak-weighted',
      peakPeriods: [3, 4, 9, 10],
      arrivalProfile: 'mid-peak',
      fixedUtilisation: 0.2,
      flexRatio: 0.5,
      urgentRatio: 0.14,
      minDeadlineBuckets: 1,
      maxDeadlineBuckets: 5,
      meanTokens: 1450,
    },
    events: [],
    weights: {},
  },
  {
    id: 'budget-squeeze',
    name: 'Budget squeeze',
    tagline: 'High overflow price - tight prepaid capacity',
    description:
      'Prepaid capacity is deliberately tight while overflow is priced at 18 per million tokens. Small scheduling differences become large modelled cost differences, highlighting the value of avoiding overflow.',
    configPatch: {
      seed: 1340,
      taskCount: 900,
      totalCapacity: 1_350_000,
      fixedUtilisation: 0.25,
      flexRatio: 0.4,
      urgentRatio: 0.15,
      overflowPricePerMillion: 18,
      prepaidFixedCost: 30,
      failureRate: 0.06,
      retryLimit: 2,
    },
    events: [],
    weights: {},
  },
  {
    id: 'quarter-end-burst',
    name: 'Quarter-end reporting burst',
    tagline: 'Back-loaded arrivals - short deadlines',
    description:
      'Most reporting tasks arrive late in a 14-bucket horizon with short windows and a temporary failure window. A stress test for deadline protection, retry overhead and late capacity contention.',
    configPatch: {
      seed: 1450,
      taskCount: 1200,
      periods: 14,
      totalCapacity: 2_400_000,
      capacityDistribution: 'back-loaded',
      peakPeriods: [9, 10, 11],
      arrivalProfile: 'back-loaded',
      fixedUtilisation: 0.2,
      flexRatio: 0.35,
      urgentRatio: 0.22,
      minDeadlineBuckets: 0,
      maxDeadlineBuckets: 3,
      meanTokens: 1600,
      failureRate: 0.08,
      retryLimit: 2,
    },
    events: [{ id: 'qe-fail-1', type: 'temporary-failure', startPeriod: 9, endPeriod: 11, magnitude: 0.18, label: 'Quarter-end transient failures' }],
    weights: {},
  },
];

export const CUSTOM_SCENARIO_ID = 'custom';

export function defaultExperimentConfig(): ExperimentConfig {
  return {
    name: 'Standard enterprise workload',
    workload: sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG }),
    events: [],
    weights: { ...DEFAULT_OBJECTIVE_WEIGHTS },
  };
}

/** Build a fresh experiment configuration for a preset (or a copy of the current one for "custom"). */
export function materializeScenario(id: string, current?: ExperimentConfig): ExperimentConfig {
  if (id === CUSTOM_SCENARIO_ID) {
    const base = current ?? defaultExperimentConfig();
    return {
      name: 'Custom experiment',
      workload: sanitizeConfig({ ...base.workload }),
      events: base.events.map((e) => ({ ...e })),
      weights: { ...base.weights },
    };
  }
  const preset = SCENARIO_PRESETS.find((p) => p.id === id);
  if (!preset) return defaultExperimentConfig();
  const patch: Partial<WorkloadConfig> = { ...preset.configPatch };
  return {
    name: preset.name,
    workload: sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG, ...patch }),
    events: preset.events.map((e) => ({ ...e })),
    weights: { ...DEFAULT_OBJECTIVE_WEIGHTS, ...preset.weights },
  };
}

export function presetById(id: string): ScenarioPreset | undefined {
  return SCENARIO_PRESETS.find((p) => p.id === id);
}

/** Human-readable one-line configuration summary used on dashboards and reports. */
export function describeConfig(exp: ExperimentConfig): string {
  const w = exp.workload;
  return `${w.taskCount.toLocaleString('en-US')} tasks · ${w.periods} buckets × ${w.bucketHours}h · ${(w.totalCapacity / 1e6).toFixed(2)}M prepaid tokens · ${Math.round(w.fixedUtilisation * 100)}% fixed utilisation · overflow ${w.currency} ${w.overflowPricePerMillion}/M`;
}
