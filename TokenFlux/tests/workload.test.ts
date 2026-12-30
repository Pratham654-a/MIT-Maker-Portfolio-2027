import { describe, expect, it } from 'vitest';
import {
  DEFAULT_WORKLOAD_CONFIG,
  MAX_IMPORT_BYTES,
  capacityWeights,
  generateCapacity,
  generateWorkload,
  parseCsvRows,
  parseWorkloadFile,
  sanitizeConfig,
  summarizeWorkload,
  WORKLOAD_CATEGORIES,
  type WorkloadConfig,
} from '../src/engine/workload';

const cfg = (patch: Partial<WorkloadConfig> = {}): WorkloadConfig => sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG, ...patch });

describe('deterministic synthetic workload generation', () => {
  it('reproduces the exact same workload for the same seed and configuration', () => {
    const a = generateWorkload(cfg({ seed: 12345, taskCount: 500 }));
    const b = generateWorkload(cfg({ seed: 12345, taskCount: 500 }));
    expect(a).toEqual(b);
    expect(a).toHaveLength(500);
  });

  it('produces different workloads for different seeds', () => {
    const a = generateWorkload(cfg({ seed: 1, taskCount: 100 }));
    const b = generateWorkload(cfg({ seed: 2, taskCount: 100 }));
    expect(a).not.toEqual(b);
  });

  it('assigns unique ids and valid field values', () => {
    const tasks = generateWorkload(cfg({ seed: 77, taskCount: 2000 }));
    const ids = new Set(tasks.map((t) => t.id));
    expect(ids.size).toBe(2000);
    for (const t of tasks) {
      expect(Number.isInteger(t.arrivalTime)).toBe(true);
      expect(t.arrivalTime).toBeGreaterThanOrEqual(0);
      expect(t.arrivalTime).toBeLessThan(12);
      expect(t.deadline).toBeGreaterThanOrEqual(t.arrivalTime);
      expect(t.deadline).toBeLessThan(12);
      expect(t.tokens).toBeGreaterThanOrEqual(16);
      expect(t.tokens).toBeLessThanOrEqual(250000);
      expect([1, 2, 3, 4, 5]).toContain(t.priority);
      expect(WORKLOAD_CATEGORIES).toContain(t.category);
      expect(t.failureProbability).toBeGreaterThanOrEqual(0);
      expect(t.failureProbability).toBeLessThanOrEqual(1);
      if (t.priority >= 4) expect(t.flexible).toBe(false);
      expect(t.status).toBe('pending');
      expect(t.retryCount).toBe(0);
    }
  });

  it('supports all configured task populations', () => {
    for (const n of [100, 500, 1000, 5000, 10000]) {
      expect(generateWorkload(cfg({ seed: 9, taskCount: n }))).toHaveLength(n);
    }
  });

  it('can produce zero tasks', () => {
    expect(generateWorkload(cfg({ taskCount: 0 }))).toEqual([]);
    const summary = summarizeWorkload([], 12);
    expect(summary.taskCount).toBe(0);
    expect(summary.totalDemandTokens).toBe(0);
    expect(summary.medianTokens).toBe(0);
  });

  it('respects urgentRatio and flexRatio approximately on large populations', () => {
    const tasks = generateWorkload(cfg({ seed: 4242, taskCount: 10000, urgentRatio: 0.3, flexRatio: 0.5 }));
    const urgent = tasks.filter((t) => t.priority >= 4).length / tasks.length;
    const flex = tasks.filter((t) => t.flexible).length / tasks.length;
    expect(urgent).toBeGreaterThan(0.25);
    expect(urgent).toBeLessThan(0.35);
    expect(flex).toBeGreaterThan(0.2);
    expect(flex).toBeLessThan(0.4);
  });

  it('summarises categories and arrival counts consistently', () => {
    const tasks = generateWorkload(cfg({ seed: 55, taskCount: 300, periods: 8, peakPeriods: [2, 3] }));
    const s = summarizeWorkload(tasks, 8);
    expect(s.taskCount).toBe(300);
    expect(Object.values(s.categoryCounts).reduce((a, b) => a + b, 0)).toBe(300);
    expect(s.arrivalCounts.reduce((a, b) => a + b, 0)).toBe(300);
    expect(s.demandByPeriod.reduce((a, b) => a + b, 0)).toBe(s.totalDemandTokens);
  });
});

describe('capacity model', () => {
  it('splits total capacity exactly across buckets', () => {
    for (const dist of ['uniform', 'front-loaded', 'back-loaded', 'peak-weighted'] as const) {
      for (const totalCapacity of [0, 1, 999_999, 2_400_000, 12_345_679]) {
        const buckets = generateCapacity(cfg({ totalCapacity, capacityDistribution: dist, fixedUtilisation: 0.22 }));
        expect(buckets.reduce((a, b) => a + b.capacity, 0)).toBe(totalCapacity);
        for (const b of buckets) {
          expect(b.capacity).toBeGreaterThanOrEqual(0);
          expect(b.reserved).toBeGreaterThanOrEqual(0);
          expect(b.prepaidAvailable).toBeGreaterThanOrEqual(0);
          expect(b.reserved + b.prepaidAvailable).toBe(b.capacity);
        }
      }
    }
  });

  it('applies fixed utilisation only to reduce available capacity', () => {
    const zero = generateCapacity(cfg({ fixedUtilisation: 0, totalCapacity: 1_000_000 }));
    const high = generateCapacity(cfg({ fixedUtilisation: 0.5, totalCapacity: 1_000_000 }));
    zero.forEach((b, i) => {
      expect(b.prepaidAvailable).toBe(b.capacity);
      expect(high[i]!.prepaidAvailable).toBeLessThanOrEqual(b.prepaidAvailable);
      expect(high[i]!.reserved).toBe(Math.round(high[i]!.capacity * 0.5));
    });
  });

  it('gives peak periods more capacity in peak-weighted mode', () => {
    const buckets = generateCapacity(cfg({ totalCapacity: 1_200_000, capacityDistribution: 'peak-weighted', peakPeriods: [3, 4] }));
    expect(buckets[3]!.capacity).toBeGreaterThan(buckets[0]!.capacity);
    expect(buckets[4]!.capacity).toBeGreaterThan(buckets[1]!.capacity);
    expect(capacityWeights(cfg({ peakPeriods: [3, 4] }))[3]).toBeGreaterThan(capacityWeights(cfg({ peakPeriods: [3, 4] }))[0]!);
  });

  it('handles a single period and clamps extreme inputs', () => {
    const buckets = generateCapacity(cfg({ periods: 1, totalCapacity: 500, peakPeriods: [0] }));
    expect(buckets).toHaveLength(1);
    expect(buckets[0]!.capacity).toBe(500);
    const s = sanitizeConfig({ ...DEFAULT_WORKLOAD_CONFIG, periods: -4, taskCount: -9, fixedUtilisation: 5, retryLimit: 99, peakPeriods: [2, 2, 55, -1] });
    expect(s.periods).toBe(1);
    expect(s.taskCount).toBe(0);
    expect(s.fixedUtilisation).toBe(1);
    expect(s.retryLimit).toBe(10);
    expect(s.peakPeriods).toEqual([]);
  });
});

describe('CSV and JSON workload import', () => {
  const csv = ['arrival,tokens,priority,deadline,flexible,category', '0,1200,5,1,false,Document processing', '2,800,2,6,true,Summarisation', '4,500,1,8,yes,Classification'].join('\n');

  it('parses valid CSV', () => {
    const res = parseWorkloadFile('tasks.csv', csv, 12);
    expect(res.ok).toBe(true);
    expect(res.format).toBe('csv');
    expect(res.tasks).toHaveLength(3);
    expect(res.tasks[0]).toMatchObject({ arrivalTime: 0, tokens: 1200, priority: 5, deadline: 1, flexible: false, category: 'Document processing' });
    expect(res.tasks[1]).toMatchObject({ arrivalTime: 2, tokens: 800, priority: 2, deadline: 6, flexible: true, category: 'Summarisation' });
    expect(new Set(res.tasks.map((t) => t.id)).size).toBe(3);
  });

  it('reports precise validation errors and returns no partial task list', () => {
    const bad = ['arrival,tokens,priority,deadline,flexible,category', '0,1200,9,1,false,Document processing', '5,0,2,2,true,Unknown category', '-1,10,2,2,maybe,Summarisation', '3,100,2,1,true,Summarisation'].join('\n');
    const res = parseWorkloadFile('bad.csv', bad, 12);
    expect(res.ok).toBe(false);
    expect(res.tasks).toEqual([]);
    expect(res.errors.length).toBeGreaterThanOrEqual(4);
    expect(res.errors.join(' ')).toMatch(/priority/);
    expect(res.errors.join(' ')).toMatch(/tokens/);
    expect(res.errors.join(' ')).toMatch(/category/);
    expect(res.errors.join(' ')).toMatch(/deadline must not be earlier/);
  });

  it('rejects malformed headers, empty files, non-JSON and oversized files', () => {
    expect(parseWorkloadFile('x.csv', '', 12).ok).toBe(false);
    expect(parseWorkloadFile('x.csv', 'a,b,c\n1,2,3', 12).errors[0]).toMatch(/header/);
    expect(parseWorkloadFile('x.json', '{not valid', 12).errors[0]).toMatch(/Invalid JSON/);
    expect(parseWorkloadFile('x.json', '{"foo": 1}', 12).ok).toBe(false);
    expect(parseWorkloadFile('x.csv', 'arrival,tokens,deadline\n' + 'x'.repeat(MAX_IMPORT_BYTES + 10), 12).errors[0]).toMatch(/limit/);
  });

  it('parses valid JSON and supports quoted CSV fields', () => {
    const json = JSON.stringify({ tasks: [{ arrival: 1, tokens: 300, priority: 3, deadline: 4, flexible: true, category: 'Code analysis', failureProbability: 0.1 }] });
    const res = parseWorkloadFile('tasks.json', json, 12);
    expect(res.ok).toBe(true);
    expect(res.tasks[0]).toMatchObject({ arrivalTime: 1, tokens: 300, category: 'Code analysis', failureProbability: 0.1 });
    const rows = parseCsvRows('a,b\n"hello, ""world""",2');
    expect(rows).toEqual([['a', 'b'], ['hello, "world"', '2']]);
  });

  it('rejects flexible urgent tasks and deadlines outside the horizon', () => {
    const bad = ['arrival,tokens,priority,deadline,flexible,category', '0,100,5,2,true,Summarisation', '0,100,2,12,false,Summarisation'].join('\n');
    const res = parseWorkloadFile('bad.csv', bad, 12);
    expect(res.ok).toBe(false);
    expect(res.errors.join(' ')).toMatch(/urgent tasks/);
    expect(res.errors.join(' ')).toMatch(/deadline must be an integer between 0 and 11/);
  });
});

it('rejects ambiguous columns and JSON coercion, retaining unique duplicate task identities', () => {
  expect(parseWorkloadFile('x.csv', 'arrival,tokens,tokens,deadline\n0,10,30,1', 2).ok).toBe(false);
  const row = { arrival: 0, tokens: 42, deadline: 1, id: 'task' };
  for (const invalid of [{ priority: true }, { retryCount: null }, { failureProbability: false }]) {
    expect(parseWorkloadFile('x.json', JSON.stringify([{ ...row, ...invalid }]), 2).ok).toBe(false);
  }
  const res = parseWorkloadFile('x.json', JSON.stringify([row, { ...row, id: 'task-2' }, row, row]), 2);
  expect(res.tasks.map(t => t.id)).toEqual(['task', 'task-2', 'task-3', 'task-4']);
});
