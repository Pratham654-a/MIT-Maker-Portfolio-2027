import { readFileSync } from 'node:fs';
import { expect, it } from 'vitest';

// Audit recorded observations without importing or running the simulator.
type Observation = [number, number, number, number, number, number, number, number, number, boolean];
type RecordSet = {
  id: string;
  rows: Observation[];
  relative: number;
  stats: {
    costSavings: { mean: number; ci95Lower: number; ci95Upper: number; positives: number; negatives: number; ties: number };
    comparableSavings: { n: number } | null;
  };
};

it('reconciles the frozen holdout ledger and independently reconstructs paired results', () => {
  const { algorithms } = JSON.parse(readFileSync('benchmarks/master-b.json', 'utf8')) as { algorithms: RecordSet[] };
  expect(algorithms.map(a => a.id)).toEqual(['fcfs', 'edf', 'priority-greedy', 'best-fit', 'multi-objective', 'pcads']);
  const baseline = algorithms[0]!.rows;
  for (const a of algorithms) {
    expect(a.rows).toHaveLength(30);
    const diffs = a.rows.map(([seed, bill, overflow, repeat, rejected, completed, onTime, utilisation, ms], i) => {
      expect(seed).toBe(1730294101 + i);
      expect(bill).toBeCloseTo(12 + overflow, 10);
      expect(overflow * 1e6 / 9).toBeCloseTo(Math.round(overflow * 1e6 / 9), 6);
      expect(repeat >= 0 && repeat <= overflow && rejected === 0).toBe(true);
      expect(onTime <= completed && completed <= 1000 && utilisation >= 0 && utilisation <= 1 && ms >= 0).toBe(true);
      return baseline[i]![1] - bill;
    });
    const mean = diffs.reduce((sum, d) => sum + d, 0) / 30;
    const margin = 2.045229642 * Math.sqrt(diffs.reduce((sum, d) => sum + (d - mean) ** 2, 0) / (29 * 30));
    const s = a.stats.costSavings;
    expect(s.mean).toBeCloseTo(mean, 11);
    expect(s.ci95Lower).toBeCloseTo(mean - margin, 8);
    expect(s.ci95Upper).toBeCloseTo(mean + margin, 8);
    expect(a.relative).toBeCloseTo(diffs.reduce((sum, d, i) => sum + d / baseline[i]![1], 0) / 30, 11);
    expect(s.positives).toBe(diffs.filter(d => d > 1e-12).length);
    expect(s.negatives).toBe(diffs.filter(d => d < -1e-12).length);
    expect(s.ties).toBe(diffs.filter(d => Math.abs(d) <= 1e-12).length);
    expect(a.stats.comparableSavings?.n ?? 0).toBe(a.rows.filter(r => r[9]).length);
  }
});
