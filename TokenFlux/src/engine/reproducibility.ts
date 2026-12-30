import { APP_VERSION, ENGINE_VERSION } from './version';
import type { PricingConfig } from './finance';
import type { FailureEvent, ObjectiveWeights } from './scheduler/model';

export interface ReproducibilityInfo {
  app: string;
  appVersion: string;
  engineVersion: string;
  seed: number | null;
  seeds: number[];
  algorithm: string | null;
  baselineAlgorithm: string;
  scenarioName: string | null;
  taskSource: 'generated' | 'imported' | 'unknown';
  taskCount: number | null;
  periods: number | null;
  events: FailureEvent[];
  weights: ObjectiveWeights | null;
  pricing: PricingConfig | null;
  reproducibilityNote: string;
  limitations: string[];
}

export const REPRODUCIBILITY_NOTE =
  'Deterministic given the saved seed(s), workload configuration, algorithm, failure events, objective weights, pricing assumptions and engine version. Wall-clock compute times are measured on the local device and will differ between runs.';

export const REPRODUCIBILITY_LIMITATIONS = [
  'Workloads are synthetic deterministic populations generated locally from the seed and configuration (or user-imported task lists); they are not live provider traffic.',
  'Financial values are illustrative estimates using user-editable prices, not invoices or provider quotes.',
  'Algorithm compute time is measured in this browser and varies with hardware, thermal state and load.',
  'Heuristic algorithms are not guaranteed to be optimal; the exact solver applies only to a separate small atomic model.',
  'Structural output validation checks schema and formatting rules only and does not establish factual accuracy or semantic correctness.',
];

export function buildReproducibility(input: {
  seed?: number | null;
  seeds?: number[];
  algorithm?: string | null;
  scenarioName?: string | null;
  taskSource?: 'generated' | 'imported' | 'unknown';
  taskCount?: number | null;
  periods?: number | null;
  events?: FailureEvent[];
  weights?: ObjectiveWeights | null;
  pricing?: PricingConfig | null;
}): ReproducibilityInfo {
  const seeds = input.seeds && input.seeds.length > 0 ? [...input.seeds] : input.seed !== undefined && input.seed !== null ? [input.seed] : [];
  return {
    app: 'TokenFlux',
    appVersion: APP_VERSION,
    engineVersion: ENGINE_VERSION,
    seed: input.seed ?? seeds[0] ?? null,
    seeds,
    algorithm: input.algorithm ?? null,
    baselineAlgorithm: 'fcfs',
    scenarioName: input.scenarioName ?? null,
    taskSource: input.taskSource ?? 'unknown',
    taskCount: input.taskCount ?? null,
    periods: input.periods ?? null,
    events: input.events ? input.events.map((e) => ({ ...e })) : [],
    weights: input.weights ? { ...input.weights } : null,
    pricing: input.pricing ? { ...input.pricing } : null,
    reproducibilityNote: REPRODUCIBILITY_NOTE,
    limitations: [...REPRODUCIBILITY_LIMITATIONS],
  };
}
