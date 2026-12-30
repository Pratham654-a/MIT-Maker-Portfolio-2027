/**
 * Exact reference solver for a small, NON-PREEMPTIVE ("atomic") scheduling model.
 *
 * Model: each task is assigned as a whole to one bucket t with
 * arrival <= t <= deadline, or left unassigned (a deadline violation). Tokens beyond
 * a bucket's prepaid capacity are overflow. Objective:
 *
 *   cost = overflowTokens × overflowPricePerMillion / 1e6 + unassignedTasks × violationPenalty
 *
 * The main simulator is preemptive (tasks can be split across buckets), so this exact
 * solver is a reference for the atomic model only. Exhaustive enumeration with
 * branch-and-bound is feasible for <= 8 tasks and <= 6 buckets. Heuristic results
 * under the same atomic model are compared against this exact optimum.
 */
import { mulberry32 } from '../rng';
import { ALGORITHMS, type AlgorithmId, type ObjectiveWeights, sanitizeWeights, DEFAULT_OBJECTIVE_WEIGHTS, priorityFactor } from './model';

export interface AtomicTask {
  id: string;
  arrival: number;
  deadline: number;
  tokens: number;
  priority: number;
}

export interface AtomicScenario {
  periods: number;
  /** Prepaid capacity (tokens) available in each bucket; expires at bucket end. */
  bucketCapacity: number[];
  tasks: AtomicTask[];
  overflowPricePerMillion: number;
  /** Cost charged for each task that is not completed by its deadline. */
  violationPenalty: number;
  weights: ObjectiveWeights;
}

export interface AtomicSolution {
  cost: number;
  overflowTokens: number;
  overflowCost: number;
  violations: number;
  /** For each task (in scenario order): assigned bucket or null if unassigned. */
  assignment: (number | null)[];
  label: string;
  optimal: boolean;
  nodesExplored: number;
}

export function atomicCost(scenario: AtomicScenario, assignment: (number | null)[]): Omit<AtomicSolution, 'label' | 'optimal' | 'nodesExplored' | 'assignment'> {
  const used = new Array<number>(scenario.periods).fill(0);
  let violations = 0;
  const price = scenario.overflowPricePerMillion / 1_000_000;
  for (let i = 0; i < scenario.tasks.length; i++) {
    const t = assignment[i];
    const task = scenario.tasks[i]!;
    if (t === null || t === undefined || !Number.isInteger(t) || t < task.arrival || t > task.deadline || t < 0 || t >= scenario.periods) {
      violations++;
      continue;
    }
    used[t] = (used[t] ?? 0) + task.tokens;
  }
  let overflowTokens = 0;
  for (let t = 0; t < scenario.periods; t++) {
    overflowTokens += Math.max(0, (used[t] ?? 0) - (scenario.bucketCapacity[t] ?? 0));
  }
  const overflowCost = overflowTokens * price;
  return { cost: overflowCost + violations * scenario.violationPenalty, overflowTokens, overflowCost, violations };
}

function atomicCostFromUsage(usage: number[], violations: number, scenario: AtomicScenario): number {
  let overflow = 0;
  for (let t = 0; t < scenario.periods; t++) overflow += Math.max(0, (usage[t] ?? 0) - (scenario.bucketCapacity[t] ?? 0));
  return overflow * (scenario.overflowPricePerMillion / 1_000_000) + violations * scenario.violationPenalty;
}

/** Exact minimum-cost assignment by exhaustive enumeration with branch-and-bound. */
export function solveAtomicExact(scenario: AtomicScenario): AtomicSolution {
  const n = scenario.tasks.length;
  const P = scenario.periods;
  if (n > 8 || !Number.isInteger(P) || P < 1 || P > 6) throw new RangeError('Atomic solver supports at most 8 tasks and 1–6 buckets.');
  if (scenario.bucketCapacity.length !== P ||
      [scenario.overflowPricePerMillion, scenario.violationPenalty, ...scenario.bucketCapacity].some(v => !Number.isFinite(v) || v < 0) ||
      scenario.tasks.some(t => !Number.isInteger(t.arrival) || !Number.isInteger(t.deadline) || !Number.isSafeInteger(t.tokens) || t.tokens < 1)) {
    throw new RangeError('Invalid atomic task, price, penalty or capacity.');
  }
  const price = scenario.overflowPricePerMillion / 1_000_000;
  const options: number[][] = scenario.tasks.map((task) => {
    const opts: number[] = [];
    const hi = Math.min(P - 1, task.deadline);
    for (let t = Math.max(0, task.arrival); t <= hi; t++) opts.push(t);
    return opts;
  });
  // Order tasks with fewer feasible buckets first to prune earlier.
  const order = Array.from({ length: n }, (_, i) => i).sort((a, b) => options[a]!.length - options[b]!.length || a - b);

  const usage = new Array<number>(P).fill(0);
  const current = new Array<number | null>(n).fill(null);
  const best = new Array<number | null>(n).fill(null);
  let bestCost = Number.POSITIVE_INFINITY;
  let nodes = 0;

  const dfs = (depth: number, unassigned: number) => {
    nodes++;
    const cost = atomicCostFromUsage(usage, unassigned, scenario);
    if (cost >= bestCost - 1e-12) return; // pruning: costs can only increase
    if (depth === order.length) {
      bestCost = cost;
      for (let i = 0; i < n; i++) best[i] = current[i] ?? null;
      return;
    }
    const taskIndex = order[depth]!;
    const task = scenario.tasks[taskIndex]!;
    // Try buckets with the most remaining prepaid room first to find good incumbents early.
    const opts = [...(options[taskIndex] ?? [])].sort((a, b) => {
      const roomA = (scenario.bucketCapacity[a] ?? 0) - (usage[a] ?? 0);
      const roomB = (scenario.bucketCapacity[b] ?? 0) - (usage[b] ?? 0);
      return roomB - roomA || a - b;
    });
    for (const t of opts) {
      const before = usage[t] ?? 0;
      const cap = scenario.bucketCapacity[t] ?? 0;
      const overflowBefore = Math.max(0, before - cap);
      const overflowAfter = Math.max(0, before + task.tokens - cap);
      const addedCost = (overflowAfter - overflowBefore) * price;
      const nextCost = cost + addedCost;
      if (nextCost >= bestCost - 1e-12) continue;
      usage[t] = before + task.tokens;
      current[taskIndex] = t;
      dfs(depth + 1, unassigned);
      usage[t] = before;
    }
    // Option: leave unassigned (violation).
    if (cost + scenario.violationPenalty < bestCost - 1e-12) {
      current[taskIndex] = null;
      dfs(depth + 1, unassigned + 1);
    }
  };

  dfs(0, 0);
  const evaluated = atomicCost(scenario, best);
  return {
    ...evaluated,
    cost: bestCost === Number.POSITIVE_INFINITY ? evaluated.cost : bestCost,
    assignment: best,
    label: 'Exact reference (enumeration)',
    optimal: true,
    nodesExplored: nodes,
  };
}

export type AtomicHeuristicId = 'atomic-edf' | 'atomic-priority' | 'atomic-best-fit' | 'atomic-multi-objective';

function runAtomicGreedy(scenario: AtomicScenario, id: Exclude<AtomicHeuristicId, 'atomic-multi-objective'>, params?: { urgency: number; priority: number; size: number }): AtomicSolution {
  const n = scenario.tasks.length;
  const P = scenario.periods;
  const assignment = new Array<number | null>(n).fill(null);
  const assigned = new Array<boolean>(n).fill(false);
  const remaining = scenario.bucketCapacity.map((c) => c);

  for (let t = 0; t < P; t++) {
    const pending: number[] = [];
    for (let i = 0; i < n; i++) {
      if (assigned[i]) continue;
      const task = scenario.tasks[i]!;
      if (task.arrival <= t) pending.push(i);
    }
    // Tasks at their deadline must be placed now (overflow is allowed).
    const due = pending
      .filter((i) => scenario.tasks[i]!.deadline <= t)
      .sort((a, b) => scenario.tasks[a]!.priority - scenario.tasks[b]!.priority || scenario.tasks[a]!.deadline - scenario.tasks[b]!.deadline);
    for (const i of due) {
      assignment[i] = t;
      assigned[i] = true;
      remaining[t] = (remaining[t] ?? 0) - scenario.tasks[i]!.tokens;
    }
    // Optional tasks that still have later deadlines: fill prepaid room only.
    const optional = pending.filter((i) => !assigned[i]);
    const score = (i: number): number => {
      const task = scenario.tasks[i]!;
      const slack = task.deadline - t;
      const pf = priorityFactor(task.priority);
      switch (id) {
        case 'atomic-edf':
          return -slack * 1000 + pf;
        case 'atomic-priority':
          return task.priority * 1000 - slack;
        case 'atomic-best-fit':
          return task.tokens * 10 - slack;
      }
    };
    optional.sort((a, b) => score(b) - score(a) || a - b);
    for (const i of optional) {
      const task = scenario.tasks[i]!;
      if (task.tokens <= (remaining[t] ?? 0)) {
        assignment[i] = t;
        assigned[i] = true;
        remaining[t] = (remaining[t] ?? 0) - task.tokens;
      }
    }
    // Unplaced tasks that cannot fit anywhere are left for later buckets or marked
    // unassigned at the end if they never get placed.
  }
  // Try placing still-unassigned tasks in any feasible bucket with leftover capacity before giving up.
  for (let i = 0; i < n; i++) {
    if (assigned[i]) continue;
    const task = scenario.tasks[i]!;
    for (let t = Math.max(0, task.arrival); t <= Math.min(P - 1, task.deadline); t++) {
      if (task.tokens <= (remaining[t] ?? 0)) {
        assignment[i] = t;
        assigned[i] = true;
        remaining[t] = (remaining[t] ?? 0) - task.tokens;
        break;
      }
    }
  }
  void params;
  const res = atomicCost(scenario, assignment);
  return { ...res, assignment, label: id, optimal: false, nodesExplored: n * P };
}

function runAtomicMultiObjective(scenario: AtomicScenario): AtomicSolution {
  // Bounded local search over deterministic parameter candidates, evaluated with the exact atomic cost function.
  const w = sanitizeWeights(scenario.weights);
  const candidates = [
    { urgency: 0.6 + 0.35 * w.deadlineViolations, priority: 0.5 + 0.6 * w.priorityDelay, size: 0.3 + 0.5 * w.completionRate },
    { urgency: 1.6, priority: 0.8, size: 0.6 },
    { urgency: 0.5, priority: 2.0, size: 0.4 },
    { urgency: 0.8, priority: 0.6, size: 2.5 },
  ];
  const n = scenario.tasks.length;
  const P = scenario.periods;
  let best: AtomicSolution | null = null;
  for (const params of candidates) {
    // Scoring-based greedy with parameters.
    const assignment = new Array<number | null>(n).fill(null);
    const assigned = new Array<boolean>(n).fill(false);
    const remaining = scenario.bucketCapacity.map((c) => c);
    for (let t = 0; t < P; t++) {
      const due = [];
      const optional = [];
      for (let i = 0; i < n; i++) {
        if (assigned[i]) continue;
        const task = scenario.tasks[i]!;
        if (task.arrival > t) continue;
        if (task.deadline <= t) due.push(i);
        else optional.push(i);
      }
      due.sort((a, b) => scenario.tasks[a]!.priority - scenario.tasks[b]!.priority || scenario.tasks[b]!.tokens - scenario.tasks[a]!.tokens);
      for (const i of due) {
        assignment[i] = t;
        assigned[i] = true;
        remaining[t] = (remaining[t] ?? 0) - scenario.tasks[i]!.tokens;
      }
      optional.sort((a, b) => atomicScore(b, t, scenario, params) - atomicScore(a, t, scenario, params) || a - b);
      for (const i of optional) {
        const task = scenario.tasks[i]!;
        if (task.tokens <= (remaining[t] ?? 0)) {
          assignment[i] = t;
          assigned[i] = true;
          remaining[t] = (remaining[t] ?? 0) - task.tokens;
        }
      }
    }
    // Place leftover unassigned tasks into compatible leftover capacity if possible.
    for (let i = 0; i < n; i++) {
      if (assigned[i]) continue;
      const task = scenario.tasks[i]!;
      for (let t = Math.max(0, task.arrival); t <= Math.min(P - 1, task.deadline); t++) {
        if (task.tokens <= (remaining[t] ?? 0)) {
          assignment[i] = t;
          assigned[i] = true;
          remaining[t] = (remaining[t] ?? 0) - task.tokens;
          break;
        }
      }
    }
    const res = atomicCost(scenario, assignment);
    const sol: AtomicSolution = { ...res, assignment, label: 'atomic-multi-objective', optimal: false, nodesExplored: n * P * candidates.length };
    if (!best || sol.cost < best.cost - 1e-12) best = sol;
  }
  return best!;
}

function atomicScore(i: number, t: number, scenario: AtomicScenario, params: { urgency: number; priority: number; size: number }): number {
  const task = scenario.tasks[i]!;
  const slack = Math.max(0, task.deadline - t);
  const pf = priorityFactor(task.priority);
  const urgency = params.urgency * pf * (1 / (slack + 1)) * 4;
  const priority = params.priority * pf * (1 / (slack + 1)) * 2;
  const size = -params.size * (task.tokens / Math.max(1, scenario.bucketCapacity[t] ?? 1)); // smaller tasks preferred (fit more)
  return urgency + priority + size;
}

export function runAtomicHeuristic(scenario: AtomicScenario, id: AtomicHeuristicId): AtomicSolution {
  if (id === 'atomic-multi-objective') return runAtomicMultiObjective(scenario);
  return runAtomicGreedy(scenario, id);
}

export function runAllAtomicHeuristics(scenario: AtomicScenario): AtomicSolution[] {
  return (['atomic-edf', 'atomic-priority', 'atomic-best-fit', 'atomic-multi-objective'] as AtomicHeuristicId[]).map((id) => ({
    ...runAtomicHeuristic(scenario, id),
    label: ATOMIC_HEURISTIC_LABELS[id],
  }));
}

export const ATOMIC_HEURISTIC_LABELS: Record<AtomicHeuristicId, string> = {
  'atomic-edf': 'Atomic EDF greedy',
  'atomic-priority': 'Atomic priority greedy',
  'atomic-best-fit': 'Atomic best-fit (largest-first)',
  'atomic-multi-objective': 'Atomic multi-objective greedy + parameter search',
};

/** Deterministic small atomic scenario used by the benchmark UI's exact-reference panel. */
export function buildAtomicReferenceScenario(seed = 7, weights: ObjectiveWeights = DEFAULT_OBJECTIVE_WEIGHTS): AtomicScenario {
  const rng = mulberry32(seed);
  const periods = 4;
  const bucketCapacity = [900, 700, 1100, 800];
  const taskCount = 6;
  const tokens = [700, 450, 600, 850, 350, 500];
  const tasks: AtomicTask[] = [];
  for (let i = 0; i < taskCount; i++) {
    const arrival = Math.floor(rng() * 3); // 0..2
    const deadline = Math.min(periods - 1, arrival + Math.floor(rng() * (periods - arrival)));
    tasks.push({
      id: `A-${i + 1}`,
      arrival,
      deadline,
      tokens: tokens[i] ?? 500,
      priority: 1 + Math.floor(rng() * 5),
    });
  }
  const overflowPricePerMillion = 12;
  const meanTokens = tokens.reduce((a, b) => a + b, 0) / tokens.length;
  const violationPenalty = (meanTokens * overflowPricePerMillion * 1.4) / 1_000_000;
  return { periods, bucketCapacity, tasks, overflowPricePerMillion, violationPenalty, weights };
}

export const ATOMIC_MODEL_ALGORITHM_IDS: AlgorithmId[] = ALGORITHMS.map((a) => a.id);
