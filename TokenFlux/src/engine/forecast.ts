import { clamp, mulberry32, roundTo } from './rng';

export type ForecastMethod = 'moving-average' | 'exponential-smoothing' | 'seasonal-baseline';

export const FORECAST_METHODS: { id: ForecastMethod; label: string; description: string }[] = [
  {
    id: 'moving-average',
    label: 'Moving average',
    description: 'Predicts the mean of the last W observations. Simple, lagging indicator; needs at least W observations.',
  },
  {
    id: 'exponential-smoothing',
    label: 'Exponential smoothing',
    description: 'Simple (single) exponential smoothing with level update Lₜ = α·xₜ + (1−α)·Lₜ₋₁. Forecasts are flat at the latest level; it does not model trend or seasonality.',
  },
  {
    id: 'seasonal-baseline',
    label: 'Seasonal baseline',
    description: 'Additive decomposition: ordinary least-squares linear trend plus average per-phase residual. Requires at least two complete seasons.',
  },
];

export interface ForecastParams {
  method: ForecastMethod;
  movingAverageWindow: number;
  alpha: number;
  seasonLength: number;
  horizon: number;
  holdoutFraction: number;
}

export const DEFAULT_FORECAST_PARAMS: ForecastParams = {
  method: 'exponential-smoothing',
  movingAverageWindow: 4,
  alpha: 0.35,
  seasonLength: 6,
  horizon: 8,
  holdoutFraction: 0.25,
};

export function sanitizeForecastParams(p: Partial<ForecastParams> | undefined): ForecastParams {
  const base = { ...DEFAULT_FORECAST_PARAMS, ...(p ?? {}) };
  const method: ForecastMethod = ['moving-average', 'exponential-smoothing', 'seasonal-baseline'].includes(base.method)
    ? base.method
    : 'exponential-smoothing';
  const num = (v: unknown, fallback: number) => {
    const n = Number(v);
    return Number.isFinite(n) ? n : fallback;
  };
  return {
    method,
    movingAverageWindow: clamp(Math.round(num(base.movingAverageWindow, 4)), 1, 24),
    alpha: clamp(num(base.alpha, 0.35), 0.01, 0.99),
    seasonLength: clamp(Math.round(num(base.seasonLength, 6)), 2, 24),
    horizon: clamp(Math.round(num(base.horizon, 8)), 1, 48),
    holdoutFraction: clamp(num(base.holdoutFraction, 0.25), 0.1, 0.5),
  };
}

export interface HistoryPoint {
  period: number;
  demand: number;
}

export interface ForecastMetrics {
  mae: number;
  rmse: number;
  wape: number | null;
  evaluatedPoints: number;
  trainSize: number;
  testSize: number;
}

export interface HoldoutPoint {
  index: number;
  actual: number;
  predicted: number | null;
  error: number | null;
}

export interface ForecastResult {
  ok: boolean;
  error?: string;
  method: ForecastMethod;
  params: ForecastParams;
  predictions: number[];
  holdout: {
    points: HoldoutPoint[];
    metrics: ForecastMetrics | null;
    message: string;
  };
  usedObservations: number;
  notes: string[];
}

function linearRegression(values: number[]): { intercept: number; slope: number } {
  const n = values.length;
  if (n < 2) return { intercept: n === 1 ? (values[0] ?? 0) : 0, slope: 0 };
  let sumX = 0;
  let sumY = 0;
  let sumXY = 0;
  let sumXX = 0;
  for (let i = 0; i < n; i++) {
    const y = values[i] ?? 0;
    sumX += i;
    sumY += y;
    sumXY += i * y;
    sumXX += i * i;
  }
  const denom = n * sumXX - sumX * sumX;
  const slope = denom === 0 ? 0 : (n * sumXY - sumX * sumY) / denom;
  const intercept = (sumY - slope * sumX) / n;
  return { intercept, slope };
}

/**
 * One-step-ahead prediction using ONLY the supplied history (oldest first).
 * Returns null when there is not enough data for the requested method.
 */
export function predictNext(history: number[], method: ForecastMethod, paramsInput: Partial<ForecastParams>): number | null {
  const params = sanitizeForecastParams({ ...paramsInput, method });
  const n = history.length;
  if (n === 0) return null;
  switch (params.method) {
    case 'moving-average': {
      const w = params.movingAverageWindow;
      if (n < w) return null;
      let sum = 0;
      for (let i = n - w; i < n; i++) sum += history[i] ?? 0;
      return sum / w;
    }
    case 'exponential-smoothing': {
      if (n < 2) return null;
      let level = history[0] ?? 0;
      for (let i = 1; i < n; i++) level = params.alpha * (history[i] ?? 0) + (1 - params.alpha) * level;
      return level;
    }
    case 'seasonal-baseline': {
      const s = params.seasonLength;
      if (n < 2 * s) return null;
      const { intercept, slope } = linearRegression(history);
      const phaseSum = new Array<number>(s).fill(0);
      const phaseCount = new Array<number>(s).fill(0);
      for (let i = 0; i < n; i++) {
        const phase = i % s;
        phaseSum[phase] = (phaseSum[phase] ?? 0) + (history[i] ?? 0) - (intercept + slope * i);
        phaseCount[phase] = (phaseCount[phase] ?? 0) + 1;
      }
      const phase = n % s;
      const seasonal = (phaseSum[phase] ?? 0) / (phaseCount[phase] ?? 1);
      return intercept + slope * n + seasonal;
    }
  }
}

/** Forecast the next `horizon` values from the full observed history. */
export function forecastFuture(history: number[], paramsInput: Partial<ForecastParams>): { ok: boolean; error?: string; predictions: number[] } {
  const params = sanitizeForecastParams(paramsInput);
  const n = history.length;
  if (n === 0) return { ok: false, error: 'No historical observations are available to forecast from.', predictions: [] };
  if (params.method === 'moving-average' && n < params.movingAverageWindow) {
    return { ok: false, error: `Moving average with window ${params.movingAverageWindow} needs at least ${params.movingAverageWindow} observations (only ${n} available).`, predictions: [] };
  }
  if (params.method === 'exponential-smoothing' && n < 2) {
    return { ok: false, error: `Exponential smoothing needs at least 2 observations (only ${n} available).`, predictions: [] };
  }
  if (params.method === 'seasonal-baseline' && n < 2 * params.seasonLength) {
    return {
      ok: false,
      error: `Seasonal baseline needs at least two complete seasons (${2 * params.seasonLength} observations for season length ${params.seasonLength}); only ${n} available.`,
      predictions: [],
    };
  }
  const predictions: number[] = [];
  if (params.method === 'moving-average') {
    const extended = [...history];
    for (let h = 0; h < params.horizon; h++) {
      const w = params.movingAverageWindow;
      let sum = 0;
      for (let i = extended.length - w; i < extended.length; i++) sum += extended[i] ?? 0;
      const value = sum / w;
      predictions.push(value);
      extended.push(value);
    }
  } else if (params.method === 'exponential-smoothing') {
    let level = history[0] ?? 0;
    for (let i = 1; i < n; i++) level = params.alpha * (history[i] ?? 0) + (1 - params.alpha) * level;
    for (let h = 0; h < params.horizon; h++) predictions.push(level);
  } else {
    const s = params.seasonLength;
    const { intercept, slope } = linearRegression(history);
    const phaseSum = new Array<number>(s).fill(0);
    const phaseCount = new Array<number>(s).fill(0);
    for (let i = 0; i < n; i++) {
      const phase = i % s;
      phaseSum[phase] = (phaseSum[phase] ?? 0) + (history[i] ?? 0) - (intercept + slope * i);
      phaseCount[phase] = (phaseCount[phase] ?? 0) + 1;
    }
    for (let h = 0; h < params.horizon; h++) {
      const phase = (n + h) % s;
      const seasonal = (phaseSum[phase] ?? 0) / (phaseCount[phase] ?? 1);
      predictions.push(intercept + slope * (n + h) + seasonal);
    }
  }
  return { ok: true, predictions };
}

export function computeMetrics(actual: number[], predicted: (number | null)[]): { mae: number; rmse: number; wape: number | null; evaluated: number } | null {
  let count = 0;
  let absSum = 0;
  let sqSum = 0;
  let actualSum = 0;
  for (let i = 0; i < actual.length; i++) {
    const p = predicted[i];
    const a = actual[i];
    if (p === null || p === undefined || a === undefined || !Number.isFinite(p) || !Number.isFinite(a)) continue;
    const err = a - p;
    absSum += Math.abs(err);
    sqSum += err * err;
    actualSum += Math.abs(a);
    count++;
  }
  if (count === 0) return null;
  return {
    mae: absSum / count,
    rmse: Math.sqrt(sqSum / count),
    wape: actualSum > 0 ? absSum / actualSum : null,
    evaluated: count,
  };
}

/**
 * Time-ordered holdout validation. The last `holdoutFraction` of observations is
 * evaluated with one-step-ahead predictions that only use observations strictly
 * before the predicted point (expanding window, no shuffling, no future leakage).
 */
export function validateForecast(history: number[], paramsInput: Partial<ForecastParams>): { ok: boolean; message: string; points: HoldoutPoint[]; metrics: ForecastMetrics | null } {
  const params = sanitizeForecastParams(paramsInput);
  const n = history.length;
  const testSize = Math.max(1, Math.floor(n * params.holdoutFraction));
  const trainSize = n - testSize;
  if (trainSize < 2 || testSize < 1) {
    return {
      ok: false,
      message: `Holdout validation needs at least 3 observations (have ${n}). No accuracy metrics are reported rather than inventing them.`,
      points: [],
      metrics: null,
    };
  }
  const points: HoldoutPoint[] = [];
  const predicted: (number | null)[] = [];
  const actual: number[] = [];
  let unavailable = 0;
  for (let i = trainSize; i < n; i++) {
    const p = predictNext(history.slice(0, i), params.method, params);
    if (p === null) unavailable++;
    points.push({ index: i, actual: history[i] ?? 0, predicted: p, error: p === null ? null : (history[i] ?? 0) - p });
    predicted.push(p);
    actual.push(history[i] ?? 0);
  }
  const m = computeMetrics(actual, predicted);
  if (!m || unavailable === points.length) {
    return {
      ok: false,
      message: `Not enough training observations before the holdout window for ${params.method}. Increase history length or reduce the window/season length.`,
      points,
      metrics: null,
    };
  }
  return {
    ok: true,
    message:
      unavailable > 0
        ? `${m.evaluated} of ${points.length} holdout points could be evaluated; WAPE is ${m.wape === null ? 'undefined because actual demand sums to zero' : 'reported'}.`
        : `${m.evaluated} holdout points evaluated in time order. Metrics are on synthetic or user-imported history only.`,
    points,
    metrics: { mae: m.mae, rmse: m.rmse, wape: m.wape, evaluatedPoints: m.evaluated, trainSize, testSize },
  };
}

/** Run validation + future forecast for a demand history. */
export function runForecast(history: number[], paramsInput: Partial<ForecastParams>): ForecastResult {
  const params = sanitizeForecastParams(paramsInput);
  const validation = validateForecast(history, params);
  const future = forecastFuture(history, params);
  const notes: string[] = [
    'Forecasts are statistical projections from historical/synthetic demand data, not trained machine-learning models.',
    'Holdout metrics use an expanding window in time order: prediction i only sees observations before i.',
  ];
  if (validation.metrics && validation.metrics.wape === null) {
    notes.push('WAPE is undefined (N/A) because the sum of actual holdout demand is zero.');
  }
  return {
    ok: future.ok,
    error: future.error,
    method: params.method,
    params,
    predictions: future.predictions,
    holdout: { points: validation.points, metrics: validation.ok ? validation.metrics : null, message: validation.message },
    usedObservations: history.length,
    notes,
  };
}

export interface EvaluationRow {
  index: number;
  demand: number;
  capacity: number;
  unusedCapacity: number;
  overload: number;
}

/** Compare future demand forecast with a planned prepaid capacity per future bucket. */
export function evaluateForecastAgainstCapacity(predictions: number[], capacities: number[]): EvaluationRow[] {
  return predictions.map((demand, i) => {
    const capacity = Math.max(0, capacities[i] ?? capacities[capacities.length - 1] ?? 0);
    const safeDemand = Math.max(0, demand);
    return {
      index: i,
      demand: safeDemand,
      capacity,
      unusedCapacity: Math.max(0, capacity - safeDemand),
      overload: Math.max(0, safeDemand - capacity),
    };
  });
}

export interface SyntheticHistoryParams {
  points: number;
  seed: number;
  baseDemand: number;
  trendPerPeriod: number;
  seasonAmplitude: number;
  noiseRatio: number;
  seasonLength: number;
}

export const DEFAULT_SYNTHETIC_HISTORY: SyntheticHistoryParams = {
  points: 36,
  seed: 2026,
  baseDemand: 180_000,
  trendPerPeriod: 1500,
  seasonAmplitude: 0.24,
  noiseRatio: 0.06,
  seasonLength: 6,
};

export function sanitizeSyntheticParams(p: Partial<SyntheticHistoryParams> | undefined): SyntheticHistoryParams {
  const base = { ...DEFAULT_SYNTHETIC_HISTORY, ...(p ?? {}) };
  return {
    points: clamp(Math.round(Number(base.points) || 36), 4, 240),
    seed: Math.abs(Math.round(Number(base.seed) || 2026)) || 2026,
    baseDemand: clamp(Number(base.baseDemand) || 0, 0, 1e12),
    trendPerPeriod: clamp(Number(base.trendPerPeriod) || 0, -1e10, 1e10),
    seasonAmplitude: clamp(Number(base.seasonAmplitude) || 0, 0, 1),
    noiseRatio: clamp(Number(base.noiseRatio) || 0, 0, 1),
    seasonLength: clamp(Math.round(Number(base.seasonLength) || 6), 2, 24),
  };
}

/** Deterministic synthetic historical demand: trend + sinusoidal seasonality + uniform noise. */
export function generateSyntheticHistory(paramsInput: Partial<SyntheticHistoryParams>): HistoryPoint[] {
  const p = sanitizeSyntheticParams(paramsInput);
  const rng = mulberry32((p.seed ^ 0x51ed270b) >>> 0);
  const points: HistoryPoint[] = [];
  for (let t = 0; t < p.points; t++) {
    const seasonal = 1 + p.seasonAmplitude * Math.sin((2 * Math.PI * t) / p.seasonLength);
    const base = (p.baseDemand + p.trendPerPeriod * t) * seasonal;
    const noise = base * p.noiseRatio * (rng() * 2 - 1);
    points.push({ period: t + 1, demand: Math.max(0, Math.round(base + noise)) });
  }
  return points;
}

export function historyFromDemand(demand: number[]): HistoryPoint[] {
  return demand.map((d, i) => ({ period: i + 1, demand: Math.max(0, Math.round(d)) }));
}

export const MAX_HISTORY_BYTES = 1_000_000;
export const MAX_HISTORY_POINTS = 5000;

export interface HistoryImportResult {
  ok: boolean;
  points: HistoryPoint[];
  errors: string[];
}

/** Import demand history from CSV (period,demand) or JSON ([{period,demand}] or number[]). */
export function parseHistoryFile(filename: string, text: string): HistoryImportResult {
  if (text.length > MAX_HISTORY_BYTES) return { ok: false, points: [], errors: [`File exceeds the ${MAX_HISTORY_BYTES / 1_000_000} MB limit.`] };
  if (text.trim() === '') return { ok: false, points: [], errors: ['File is empty.'] };
  const isJson = filename.toLowerCase().endsWith('.json') || text.trimStart().startsWith('[') || text.trimStart().startsWith('{');
  const points: HistoryPoint[] = [];
  if (isJson) {
    let parsed: unknown;
    try {
      parsed = JSON.parse(text);
    } catch (err) {
      return { ok: false, points: [], errors: [`Invalid JSON: ${err instanceof Error ? err.message : String(err)}`] };
    }
    const raw = Array.isArray(parsed)
      ? parsed
      : parsed && typeof parsed === 'object' && Array.isArray((parsed as { history?: unknown[]; points?: unknown[]; demand?: unknown[] }).history)
        ? (parsed as { history: unknown[] }).history
        : parsed && typeof parsed === 'object' && Array.isArray((parsed as { points?: unknown[] }).points)
          ? (parsed as { points: unknown[] }).points
          : parsed && typeof parsed === 'object' && Array.isArray((parsed as { demand?: unknown[] }).demand)
            ? (parsed as { demand: unknown[] }).demand
            : null;
    if (!raw) return { ok: false, points: [], errors: ['JSON must be an array of {period, demand} objects, {demand:[...]} or a plain number array.'] };
    if (raw.length === 0) return { ok: false, points: [], errors: ['JSON history contains no points.'] };
    if (raw.length > MAX_HISTORY_POINTS) return { ok: false, points: [], errors: [`History exceeds ${MAX_HISTORY_POINTS} points.`] };
    for (let i = 0; i < raw.length; i++) {
      const item = raw[i];
      if (typeof item === 'number') {
        if (!Number.isFinite(item) || item < 0) return { ok: false, points: [], errors: [`Row ${i + 1}: demand must be a non-negative finite number.`] };
        points.push({ period: i + 1, demand: item });
      } else if (item && typeof item === 'object') {
        const rec = item as Record<string, unknown>;
        const period = Number(rec.period ?? i + 1);
        const demand = Number(rec.demand);
        if (!Number.isFinite(demand) || demand < 0) return { ok: false, points: [], errors: [`Row ${i + 1}: demand must be a non-negative finite number.`] };
        if (!Number.isFinite(period)) return { ok: false, points: [], errors: [`Row ${i + 1}: period must be a number.`] };
        points.push({ period, demand });
      } else {
        return { ok: false, points: [], errors: [`Row ${i + 1}: expected a number or {period, demand} object.`] };
      }
    }
  } else {
    const lines = text.replace(/^\uFEFF/, '').split(/\r?\n/).filter((l) => l.trim() !== '');
    if (lines.length < 2) return { ok: false, points: [], errors: ['CSV must have a header row and at least one data row.'] };
    const header = (lines[0] ?? '').split(',').map((h) => h.trim().toLowerCase());
    const demandIdx = header.indexOf('demand');
    const periodIdx = header.indexOf('period');
    if (demandIdx === -1) return { ok: false, points: [], errors: ['CSV header must contain a "demand" column (optional "period" column).'] };
    if (lines.length - 1 > MAX_HISTORY_POINTS) return { ok: false, points: [], errors: [`History exceeds ${MAX_HISTORY_POINTS} points.`] };
    for (let i = 1; i < lines.length; i++) {
      const cells = (lines[i] ?? '').split(',').map((c) => c.trim());
      const demand = Number(cells[demandIdx]);
      const period = periodIdx >= 0 ? Number(cells[periodIdx]) : i;
      if (!Number.isFinite(demand) || demand < 0) return { ok: false, points: [], errors: [`Row ${i + 1}: demand must be a non-negative finite number.`] };
      if (!Number.isFinite(period)) return { ok: false, points: [], errors: [`Row ${i + 1}: period must be a finite number.`] };
      points.push({ period, demand });
    }
  }
  // Validate ordering when periods are provided.
  for (let i = 1; i < points.length; i++) {
    if ((points[i]?.period ?? 0) <= (points[i - 1]?.period ?? 0)) {
      return { ok: false, points: [], errors: [`Period values must be strictly increasing (row ${i + 1}).`] };
    }
  }
  return { ok: true, points, errors: [] };
}

export function roundedMetrics(m: ForecastMetrics | null): ForecastMetrics | null {
  if (!m) return null;
  return {
    ...m,
    mae: roundTo(m.mae, 2),
    rmse: roundTo(m.rmse, 2),
    wape: m.wape === null ? null : roundTo(m.wape, 4),
  };
}
