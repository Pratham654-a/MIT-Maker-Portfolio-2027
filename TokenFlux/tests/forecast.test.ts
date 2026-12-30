import { describe, expect, it } from 'vitest';
import {
  DEFAULT_FORECAST_PARAMS,
  computeMetrics,
  evaluateForecastAgainstCapacity,
  forecastFuture,
  generateSyntheticHistory,
  historyFromDemand,
  parseHistoryFile,
  predictNext,
  runForecast,
  sanitizeForecastParams,
  validateForecast,
} from '../src/engine/forecast';

describe('forecast methods', () => {
  it('moving average: one-step and recursive forecasts match hand calculations', () => {
    const history = [10, 20, 30, 40];
    expect(predictNext(history, 'moving-average', { movingAverageWindow: 2 })).toBe(35);
    const f = forecastFuture(history, { method: 'moving-average', movingAverageWindow: 2, horizon: 3 });
    expect(f.ok).toBe(true);
    expect(f.predictions).toEqual([35, 37.5, 36.25]);
  });

  it('moving average reports insufficient data instead of guessing', () => {
    expect(predictNext([10], 'moving-average', { movingAverageWindow: 3 })).toBeNull();
    const f = forecastFuture([10, 20], { method: 'moving-average', movingAverageWindow: 3, horizon: 2 });
    expect(f.ok).toBe(false);
    expect(f.error).toMatch(/needs at least 3 observations/);
    expect(f.predictions).toEqual([]);
  });

  it('exponential smoothing follows the level update and produces a flat forecast', () => {
    expect(predictNext([10, 20, 30], 'exponential-smoothing', { alpha: 0.5 })).toBeCloseTo(22.5, 12);
    const f = forecastFuture([10, 20, 30], { method: 'exponential-smoothing', alpha: 0.5, horizon: 3 });
    expect(f.ok).toBe(true);
    expect(f.predictions.map((p) => Number(p.toFixed(8)))).toEqual([22.5, 22.5, 22.5]);
    expect(predictNext([10], 'exponential-smoothing', { alpha: 0.5 })).toBeNull();
  });

  it('seasonal baseline fits a pure linear series and a pure seasonal series', () => {
    const linear = [0, 2, 4, 6, 8, 10, 12, 14];
    const f1 = forecastFuture(linear, { method: 'seasonal-baseline', seasonLength: 4, horizon: 4 });
    expect(f1.ok).toBe(true);
    f1.predictions.forEach((p, i) => expect(p).toBeCloseTo(16 + 2 * i, 8));

    // Symmetric repeating pattern: zero within-cycle linear covariance, so slope 0.
    const seasonal = [10, 40, 40, 10, 10, 40, 40, 10];
    const f2 = forecastFuture(seasonal, { method: 'seasonal-baseline', seasonLength: 4, horizon: 4 });
    expect(f2.ok).toBe(true);
    f2.predictions.forEach((p, i) => expect(p).toBeCloseTo([10, 40, 40, 10][i]!, 8));
  });

  it('seasonal baseline requires at least two complete seasons', () => {
    const short = forecastFuture([1, 2, 3, 4, 5, 6, 7], { method: 'seasonal-baseline', seasonLength: 4, horizon: 2 });
    expect(short.ok).toBe(false);
    expect(short.error).toMatch(/two complete seasons/);
    expect(predictNext([1, 2, 3, 4], 'seasonal-baseline', { seasonLength: 4 })).toBeNull();
  });

  it('sanitizes parameters safely', () => {
    const p = sanitizeForecastParams({ method: 'nonsense' as never, alpha: 9, seasonLength: 1, horizon: -5, holdoutFraction: 0.99, movingAverageWindow: 0 });
    expect(p.method).toBe('exponential-smoothing');
    expect(p.alpha).toBe(0.99);
    expect(p.seasonLength).toBe(2);
    expect(p.horizon).toBe(1);
    expect(p.holdoutFraction).toBe(0.5);
    expect(p.movingAverageWindow).toBe(1);
  });
});

describe('time-ordered holdout validation', () => {
  const history = [12, 15, 18, 14, 20, 22, 19, 25, 27, 24, 30, 33];

  it('uses only observations strictly before each holdout point (no future leakage)', () => {
    for (const method of ['moving-average', 'exponential-smoothing', 'seasonal-baseline'] as const) {
      const params = { ...DEFAULT_FORECAST_PARAMS, method, movingAverageWindow: 3, alpha: 0.4, seasonLength: 3, holdoutFraction: 0.25 };
      const v = validateForecast(history, params);
      expect(v.ok).toBe(true);
      expect(v.points.length).toBe(3);
      v.points.forEach((pt) => {
        const expected = predictNext(history.slice(0, pt.index), method, params);
        expect(expected).not.toBeNull();
        expect(pt.predicted).toBeCloseTo(expected as number, 12);
        expect(pt.actual).toBe(history[pt.index]);
        expect(pt.error).toBeCloseTo((history[pt.index] as number) - (expected as number), 12);
      });
    }
  });

  it('mutating future observations cannot change earlier holdout predictions', () => {
    const params = { ...DEFAULT_FORECAST_PARAMS, method: 'exponential-smoothing' as const, alpha: 0.3, holdoutFraction: 0.25 };
    const a = validateForecast(history, params);
    const mutated = [...history];
    mutated[mutated.length - 1] = 999_999;
    mutated[mutated.length - 2] = -500;
    const b = validateForecast(mutated, params);
    // predictions for all points except the one whose own actual changed must be identical
    for (let i = 0; i < a.points.length - 1; i++) {
      expect(b.points[i]!.predicted).toBeCloseTo(a.points[i]!.predicted as number, 12);
    }
  });

  it('computes MAE, RMSE and WAPE from the evaluated holdout points', () => {
    const params = { ...DEFAULT_FORECAST_PARAMS, method: 'exponential-smoothing' as const, alpha: 0.5, holdoutFraction: 0.25 };
    const v = validateForecast(history, params);
    expect(v.metrics).not.toBeNull();
    const expected = computeMetrics(
      v.points.map((p) => p.actual),
      v.points.map((p) => p.predicted),
    )!;
    expect(v.metrics!.mae).toBeCloseTo(expected.mae, 12);
    expect(v.metrics!.rmse).toBeCloseTo(expected.rmse, 12);
    expect(v.metrics!.wape).toBeCloseTo(expected.wape as number, 12);
    expect(v.metrics!.trainSize).toBe(9);
    expect(v.metrics!.testSize).toBe(3);
    expect(v.metrics!.evaluatedPoints).toBe(3);
    // MAE <= RMSE, WAPE = sum|err| / sum(actual)
    expect(v.metrics!.mae).toBeLessThanOrEqual(v.metrics!.rmse);
    const absSum = v.points.reduce((a, p) => a + Math.abs(p.error as number), 0);
    const actualSum = v.points.reduce((a, p) => a + p.actual, 0);
    expect(v.metrics!.wape).toBeCloseTo(absSum / actualSum, 12);
  });

  it('returns N/A (null) WAPE when the actual holdout demand sums to zero', () => {
    const zeros = [0, 0, 0, 0, 0, 0, 0, 0];
    const v = validateForecast(zeros, { method: 'exponential-smoothing', alpha: 0.5, holdoutFraction: 0.25 });
    expect(v.ok).toBe(true);
    expect(v.metrics).not.toBeNull();
    expect(v.metrics!.mae).toBe(0);
    expect(v.metrics!.rmse).toBe(0);
    expect(v.metrics!.wape).toBeNull();
  });

  it('handles insufficient data and unavailable methods gracefully', () => {
    const tooShort = validateForecast([10, 20], { method: 'exponential-smoothing' });
    expect(tooShort.ok).toBe(false);
    expect(tooShort.metrics).toBeNull();
    expect(tooShort.message).toMatch(/No accuracy metrics are reported/);
    const insufficientForSeason = validateForecast([1, 2, 3, 4, 5, 6], { method: 'seasonal-baseline', seasonLength: 4, holdoutFraction: 0.25 });
    expect(insufficientForSeason.ok).toBe(false);
    expect(insufficientForSeason.metrics).toBeNull();
  });

  it('runForecast combines validation and future predictions and attaches honest notes', () => {
    const r = runForecast(history, { method: 'moving-average', movingAverageWindow: 3, horizon: 4, holdoutFraction: 0.25 });
    expect(r.ok).toBe(true);
    expect(r.predictions).toHaveLength(4);
    expect(r.holdout.metrics).not.toBeNull();
    expect(r.notes.join(' ')).toMatch(/not trained machine-learning models/);
    const failing = runForecast([1, 2], { method: 'seasonal-baseline', seasonLength: 3, horizon: 2 });
    expect(failing.ok).toBe(false);
    expect(failing.error).toBeTruthy();
    expect(failing.holdout.metrics).toBeNull();
  });
});

describe('capacity comparison and synthetic/imported history', () => {
  it('evaluates predicted unused capacity and overload against planned capacity', () => {
    const rows = evaluateForecastAgainstCapacity([120, 80, -5], [100, 100, 50]);
    expect(rows.map((r) => r.unusedCapacity)).toEqual([0, 20, 50]);
    expect(rows.map((r) => r.overload)).toEqual([20, 0, 0]);
    expect(rows[2]!.demand).toBe(0);
  });

  it('generates deterministic synthetic history', () => {
    const a = generateSyntheticHistory({ points: 24, seed: 5, baseDemand: 1000, seasonLength: 6 });
    const b = generateSyntheticHistory({ points: 24, seed: 5, baseDemand: 1000, seasonLength: 6 });
    const c = generateSyntheticHistory({ points: 24, seed: 6, baseDemand: 1000, seasonLength: 6 });
    expect(a).toEqual(b);
    expect(a).not.toEqual(c);
    expect(a).toHaveLength(24);
    expect(a.every((p) => p.demand >= 0 && Number.isInteger(p.demand))).toBe(true);
    expect(a.map((p) => p.period)).toEqual(Array.from({ length: 24 }, (_, i) => i + 1));
    expect(historyFromDemand([5, 6.4])).toEqual([{ period: 1, demand: 5 }, { period: 2, demand: 6 }]);
  });

  it('imports valid CSV/JSON history and rejects malformed input', () => {
    const csv = parseHistoryFile('d.csv', 'period,demand\n1,100\n2,150\n3,120');
    expect(csv.ok).toBe(true);
    expect(csv.points).toHaveLength(3);
    expect(csv.points[1]).toEqual({ period: 2, demand: 150 });
    expect(parseHistoryFile('d.csv', 'demand\n10\n20').points).toHaveLength(2);
    expect(parseHistoryFile('d.json', '[10, 20, 30]').points).toHaveLength(3);
    expect(parseHistoryFile('d.json', '{"demand":[1,2,3]}').ok).toBe(true);
    expect(parseHistoryFile('d.json', '{"period":[1]}').ok).toBe(false);
    expect(parseHistoryFile('d.csv', 'period,demand\n1,-5').errors[0]).toMatch(/demand/);
    expect(parseHistoryFile('d.csv', 'period,demand\n1,abc').ok).toBe(false);
    expect(parseHistoryFile('d.csv', 'period,demand\n2,10\n1,20').errors[0]).toMatch(/strictly increasing/);
    expect(parseHistoryFile('d.csv', '').ok).toBe(false);
    expect(parseHistoryFile('d.json', '{bad').errors[0]).toMatch(/Invalid JSON/);
    expect(parseHistoryFile('d.csv', 'x'.repeat(1_000_001)).ok).toBe(false);
  });
});
