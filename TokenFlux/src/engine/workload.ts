import { clamp, mulberry32, randomNormal } from './rng';

export const WORKLOAD_CATEGORIES = [
  'Document processing',
  'Summarisation',
  'Classification',
  'Data extraction',
  'Batch analysis',
  'Report generation',
  'Code analysis',
] as const;
export type WorkloadCategory = (typeof WORKLOAD_CATEGORIES)[number];

export const CATEGORY_WEIGHTS: Record<WorkloadCategory, number> = {
  'Document processing': 0.2,
  Summarisation: 0.18,
  Classification: 0.16,
  'Data extraction': 0.15,
  'Batch analysis': 0.12,
  'Report generation': 0.1,
  'Code analysis': 0.09,
};

/** Relative token size of a task in each category (multiplies meanTokens). */
export const CATEGORY_TOKEN_MULTIPLIER: Record<WorkloadCategory, number> = {
  'Document processing': 1.25,
  Summarisation: 1.05,
  Classification: 0.55,
  'Data extraction': 0.85,
  'Batch analysis': 1.4,
  'Report generation': 1.15,
  'Code analysis': 1.1,
};

export const TASK_COUNT_OPTIONS = [100, 500, 1000, 5000, 10000] as const;

export type CapacityDistribution = 'uniform' | 'front-loaded' | 'back-loaded' | 'peak-weighted';
export type ArrivalProfile = 'uniform' | 'front-loaded' | 'back-loaded' | 'mid-peak';

export const ARRIVAL_PROFILES: ArrivalProfile[] = ['uniform', 'front-loaded', 'back-loaded', 'mid-peak'];
export const CAPACITY_DISTRIBUTIONS: CapacityDistribution[] = ['uniform', 'front-loaded', 'back-loaded', 'peak-weighted'];

export type TaskPriority = 1 | 2 | 3 | 4 | 5;
export type TaskStatus = 'pending' | 'completed' | 'failed' | 'deferred';

export interface Task {
  id: string;
  index: number;
  arrivalTime: number;
  tokens: number;
  priority: TaskPriority;
  deadline: number;
  flexible: boolean;
  category: WorkloadCategory;
  status: TaskStatus;
  retryCount: number;
  failureProbability: number;
}

export interface WorkloadConfig {
  /** Deterministic seed shared by workload generation and failure rolls. */
  seed: number;
  taskCount: number;
  /** Number of time buckets in the scheduling horizon. */
  periods: number;
  /** Hours per bucket (display only; 1 = hourly buckets). */
  bucketHours: number;
  /** Total prepaid token capacity across the horizon. */
  totalCapacity: number;
  capacityDistribution: CapacityDistribution;
  /** Bucket indices (0-based) treated as peak periods. */
  peakPeriods: number[];
  /** Fraction of each bucket's capacity already committed to fixed existing utilisation. */
  fixedUtilisation: number;
  flexRatio: number;
  urgentRatio: number;
  /** Base per-attempt failure probability for a task. */
  failureRate: number;
  retryLimit: number;
  /**
   * Optional simulated output-validation simulation (default 0 = off).
   * When > 0, a task whose execution succeeds has its output "validated" by a
   * reproducible synthetic roll with this rejection probability. This is a
   * simulation of output reliability, NOT the deterministic JSON validation engine.
   */
  validationFailureRate: number;
  /** Maximum retries after a simulated validation rejection (0 = no retry). */
  validationRetryLimit: number;
  /** Base retry backoff in buckets after a simulated validation rejection (exponential, capped at 8). */
  validationRetryBackoff: number;
  minDeadlineBuckets: number;
  maxDeadlineBuckets: number;
  meanTokens: number;
  /** Log-normal sigma for token demand spread. */
  tokenSpread: number;
  arrivalProfile: ArrivalProfile;
  overflowPricePerMillion: number;
  prepaidFixedCost: number;
  reservedCapacityFixedCost?: number;
  currency: string;
}

export interface BucketCapacity {
  period: number;
  startHour: number;
  endHour: number;
  capacity: number;
  reserved: number;
  prepaidAvailable: number;
  weight: number;
}

export const DEFAULT_WEIGHTS = {
  overflowCost: 1,
  deadlineViolations: 1.2,
  priorityDelay: 0.8,
  unusedCapacity: 0.6,
  completionRate: 1,
  computationOverhead: 0.2,
} as const;

export const DEFAULT_WORKLOAD_CONFIG: WorkloadConfig = {
  seed: 20260417,
  taskCount: 1000,
  periods: 12,
  bucketHours: 1,
  totalCapacity: 1_600_000,
  capacityDistribution: 'peak-weighted',
  peakPeriods: [3, 4, 5],
  fixedUtilisation: 0.22,
  flexRatio: 0.45,
  urgentRatio: 0.12,
  failureRate: 0.05,
  retryLimit: 2,
  validationFailureRate: 0,
  validationRetryLimit: 1,
  validationRetryBackoff: 1,
  minDeadlineBuckets: 1,
  maxDeadlineBuckets: 5,
  meanTokens: 1500,
  tokenSpread: 0.55,
  arrivalProfile: 'mid-peak',
  overflowPricePerMillion: 9,
  prepaidFixedCost: 12,
  currency: 'USD',
};

export function sanitizeConfig(config: WorkloadConfig): WorkloadConfig {
  const periods = clamp(Math.round(config.periods), 1, 48);
  return {
    ...config,
    seed: Math.abs(Math.round(Number.isFinite(config.seed) ? config.seed : 1)) % 2_147_483_647 || 1,
    taskCount: clamp(Math.round(config.taskCount), 0, 20_000),
    periods,
    bucketHours: clamp(config.bucketHours, 0.25, 24),
    totalCapacity: Math.max(0, Math.round(config.totalCapacity)),
    peakPeriods: [...new Set(config.peakPeriods.map((p) => Math.round(p)).filter((p) => p >= 0 && p < periods))].sort(
      (a, b) => a - b,
    ),
    fixedUtilisation: clamp(config.fixedUtilisation, 0, 1),
    flexRatio: clamp(config.flexRatio, 0, 1),
    urgentRatio: clamp(config.urgentRatio, 0, 1),
    failureRate: clamp(config.failureRate, 0, 1),
    retryLimit: clamp(Math.round(config.retryLimit), 0, 10),
    validationFailureRate: clamp(Number.isFinite(config.validationFailureRate) ? config.validationFailureRate : 0, 0, 1),
    validationRetryLimit: clamp(Math.round(Number.isFinite(config.validationRetryLimit) ? config.validationRetryLimit : 0), 0, 10),
    validationRetryBackoff: clamp(Math.round(Number.isFinite(config.validationRetryBackoff) ? config.validationRetryBackoff : 1), 0, 8),
    minDeadlineBuckets: clamp(Math.round(config.minDeadlineBuckets), 0, periods - 1),
    maxDeadlineBuckets: clamp(Math.round(config.maxDeadlineBuckets), 0, periods - 1),
    meanTokens: clamp(config.meanTokens, 16, 200_000),
    tokenSpread: clamp(config.tokenSpread, 0, 2),
    overflowPricePerMillion: Math.max(0, config.overflowPricePerMillion),
    prepaidFixedCost: Math.max(0, config.prepaidFixedCost),
    currency: (config.currency || 'USD').slice(0, 8),
  };
}

/** Compute capacity weights for each bucket from the distribution setting. */
export function capacityWeights(config: WorkloadConfig): number[] {
  const P = Math.max(1, Math.round(config.periods));
  const peak = new Set(config.peakPeriods);
  const weights: number[] = [];
  for (let t = 0; t < P; t++) {
    const frac = P === 1 ? 0.5 : t / (P - 1);
    let w = 1;
    switch (config.capacityDistribution) {
      case 'uniform':
        w = 1;
        break;
      case 'front-loaded':
        w = 1.7 - 1.1 * frac;
        break;
      case 'back-loaded':
        w = 0.6 + 1.1 * frac;
        break;
      case 'peak-weighted':
        w = peak.has(t) ? 1.85 : 0.85;
        break;
    }
    weights.push(w);
  }
  return weights;
}

/**
 * Convert the total prepaid capacity into per-bucket capacity.
 * Each bucket's prepaid capacity expires at the end of that bucket (no carry-over).
 * `reserved` is fixed existing utilisation inside the prepaid bundle; it is never
 * available to the workload scheduler and is never charged twice.
 */
export function generateCapacity(configInput: WorkloadConfig): BucketCapacity[] {
  const config = sanitizeConfig(configInput);
  const P = config.periods;
  const weights = capacityWeights(config);
  const weightSum = weights.reduce((a, b) => a + b, 0) || 1;
  let allocated = 0;
  let cumulativeWeight = 0;
  const buckets: BucketCapacity[] = [];
  for (let t = 0; t < P; t++) {
    // Round boundaries, not each share. This conserves even a tiny contract.
    cumulativeWeight += weights[t] ?? 0;
    const through = t === P - 1 ? config.totalCapacity : Math.round(config.totalCapacity * cumulativeWeight / weightSum);
    const share = through - allocated;
    allocated += share;
    const reserved = Math.round(share * config.fixedUtilisation);
    const prepaidAvailable = Math.max(0, share - reserved);
    buckets.push({
      period: t,
      startHour: t * config.bucketHours,
      endHour: (t + 1) * config.bucketHours,
      capacity: share,
      reserved,
      prepaidAvailable,
      weight: weights[t] ?? 1,
    });
  }
  return buckets;
}

function arrivalWeights(config: WorkloadConfig): number[] {
  const P = config.periods;
  const peak = new Set(config.peakPeriods);
  const weights: number[] = [];
  for (let t = 0; t < P; t++) {
    const frac = P === 1 ? 0.5 : t / (P - 1);
    let w = 1;
    switch (config.arrivalProfile) {
      case 'uniform':
        w = 1;
        break;
      case 'front-loaded':
        w = 1.6 - 0.9 * frac;
        break;
      case 'back-loaded':
        w = 0.7 + 0.9 * frac;
        break;
      case 'mid-peak': {
        const center = (P - 1) / 2;
        const sigma = Math.max(0.75, P / 4);
        w = 0.65 + 1.1 * Math.exp(-((t - center) ** 2) / (2 * sigma * sigma));
        break;
      }
    }
    if (peak.has(t)) w *= 1.9;
    weights.push(Math.max(0.05, w));
  }
  return weights;
}

function pickWeighted<T>(items: readonly T[], weights: number[], rng: () => number): T {
  const total = weights.reduce((a, b) => a + b, 0);
  let r = rng() * total;
  for (let i = 0; i < items.length; i++) {
    r -= weights[i] ?? 0;
    if (r <= 0) return items[i] as T;
  }
  return items[items.length - 1] as T;
}

const CATEGORIES = WORKLOAD_CATEGORIES;
const CATEGORY_W = CATEGORIES.map((c) => CATEGORY_WEIGHTS[c]);

/**
 * Deterministic synthetic workload generator. The same seed and configuration always
 * produces an identical task list. These are simulated workloads, not real AI calls.
 */
export function generateWorkload(configInput: WorkloadConfig): Task[] {
  const config = sanitizeConfig(configInput);
  const rng = mulberry32((config.seed ^ 0x9e3779b9) >>> 0);
  const P = config.periods;
  const aWeights = arrivalWeights(config);
  const tasks: Task[] = [];
  const minDl = Math.min(config.minDeadlineBuckets, config.maxDeadlineBuckets);
  const maxDl = Math.max(config.minDeadlineBuckets, config.maxDeadlineBuckets);

  for (let i = 0; i < config.taskCount; i++) {
    const arrivalTime = Math.min(P - 1, Math.max(0, pickWeighted(Array.from({ length: P }, (_, t) => t), aWeights, rng)));
    const category = pickWeighted(CATEGORIES, CATEGORY_W, rng);

    // Log-normal token demand with the configured mean for this category.
    const sigma = config.tokenSpread;
    const targetMean = config.meanTokens * CATEGORY_TOKEN_MULTIPLIER[category];
    const mu = Math.log(Math.max(1, targetMean)) - (sigma * sigma) / 2;
    const raw = Math.exp(mu + sigma * randomNormal(rng));
    const tokens = clamp(Math.round(raw), 16, 250_000);

    // Priority: urgent tasks are priority 4 or 5; other tasks are 1-3.
    let priority: TaskPriority;
    if (rng() < config.urgentRatio) {
      priority = rng() < 0.62 ? 4 : 5;
    } else {
      const r = rng();
      priority = r < 0.42 ? 1 : r < 0.8 ? 2 : 3;
    }

    const flexible = priority < 4 && rng() < config.flexRatio;
    let slack: number;
    if (flexible) {
      slack = minDl + Math.floor(rng() * (maxDl - minDl + 1));
    } else {
      // Non-flexible / urgent work is given a tight window.
      const tightMax = Math.min(2, maxDl);
      slack = Math.min(tightMax, minDl) + Math.floor(rng() * (tightMax - Math.min(tightMax, minDl) + 1));
    }
    const deadline = Math.min(P - 1, arrivalTime + Math.max(0, slack));

    const categoryFactor = category === 'Code analysis' ? 1.08 : category === 'Batch analysis' ? 0.94 : 1;
    const failureProbability = Math.round(clamp(config.failureRate * categoryFactor, 0, 1) * 10_000) / 10_000;

    tasks.push({
      id: `T-${String(i + 1).padStart(5, '0')}`,
      index: i,
      arrivalTime,
      tokens,
      priority,
      deadline,
      flexible,
      category,
      status: 'pending',
      retryCount: 0,
      failureProbability,
    });
  }
  return tasks;
}

export interface WorkloadSummary {
  taskCount: number;
  totalDemandTokens: number;
  meanTokens: number;
  medianTokens: number;
  flexibleCount: number;
  urgentCount: number;
  categoryCounts: Record<string, number>;
  categoryTokens: Record<string, number>;
  arrivalCounts: number[];
  demandByPeriod: number[];
}

export function summarizeWorkload(tasks: Task[], periods: number): WorkloadSummary {
  const categoryCounts: Record<string, number> = {};
  const categoryTokens: Record<string, number> = {};
  const arrivalCounts = new Array<number>(periods).fill(0);
  const demandByPeriod = new Array<number>(periods).fill(0);
  let totalDemandTokens = 0;
  let flexibleCount = 0;
  let urgentCount = 0;
  const sorted: number[] = [];
  for (const task of tasks) {
    totalDemandTokens += task.tokens;
    sorted.push(task.tokens);
    categoryCounts[task.category] = (categoryCounts[task.category] ?? 0) + 1;
    categoryTokens[task.category] = (categoryTokens[task.category] ?? 0) + task.tokens;
    if (task.flexible) flexibleCount++;
    if (task.priority >= 4) urgentCount++;
    if (task.arrivalTime >= 0 && task.arrivalTime < periods) {
      arrivalCounts[task.arrivalTime] = (arrivalCounts[task.arrivalTime] ?? 0) + 1;
      demandByPeriod[task.arrivalTime] = (demandByPeriod[task.arrivalTime] ?? 0) + task.tokens;
    }
  }
  sorted.sort((a, b) => a - b);
  const n = sorted.length;
  const medianTokens = n === 0 ? 0 : n % 2 === 1 ? (sorted[(n - 1) / 2] as number) : ((sorted[n / 2 - 1] as number) + (sorted[n / 2] as number)) / 2;
  return {
    taskCount: n,
    totalDemandTokens,
    meanTokens: n === 0 ? 0 : totalDemandTokens / n,
    medianTokens,
    flexibleCount,
    urgentCount,
    categoryCounts,
    categoryTokens,
    arrivalCounts,
    demandByPeriod,
  };
}

// ---------------------------------------------------------------------------
// Import validation (CSV / JSON)
// ---------------------------------------------------------------------------

export const MAX_IMPORT_BYTES = 2_000_000;
export const MAX_IMPORT_TASKS = 20_000;

export interface ImportResult {
  ok: boolean;
  tasks: Task[];
  errors: string[];
  warnings: string[];
  format: 'csv' | 'json' | 'unknown';
}

const PRIORITY_VALUES = new Set([1, 2, 3, 4, 5]);

function parseBool(value: string): boolean | null {
  const v = value.trim().toLowerCase();
  if (['true', '1', 'yes', 'y', 'flexible', 'flex', 't'].includes(v)) return true;
  if (['false', '0', 'no', 'n', 'fixed', 'non-flexible', 'rigid', 'f'].includes(v)) return false;
  return null;
}

/** Minimal RFC-4180 style CSV parser (supports quotes, embedded commas and newlines). */
export function parseCsvRows(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let field = '';
  let inQuotes = false;
  const src = text.replace(/^\uFEFF/, '');
  for (let i = 0; i < src.length; i++) {
    const ch = src[i];
    if (inQuotes) {
      if (ch === '"') {
        if (src[i + 1] === '"') {
          field += '"';
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field += ch;
      }
      continue;
    }
    if (ch === '"') {
      if (field.length === 0) inQuotes = true;
      else field += ch;
    } else if (ch === ',') {
      row.push(field);
      field = '';
    } else if (ch === '\n' || ch === '\r') {
      if (ch === '\r' && src[i + 1] === '\n') i++;
      row.push(field);
      field = '';
      if (row.some((c) => c.trim() !== '')) rows.push(row);
      row = [];
    } else {
      field += ch;
    }
  }
  if (field.length > 0 || row.length > 0) {
    row.push(field);
    if (row.some((c) => c.trim() !== '')) rows.push(row);
  }
  if (inQuotes) throw new Error('Unterminated quoted field in CSV input.');
  return rows;
}

function normalizeHeader(h: string): string {
  return h.trim().toLowerCase().replace(/[\s_-]+/g, '');
}

const HEADER_ALIASES: Record<string, string> = {
  id: 'id',
  taskid: 'id',
  arrival: 'arrival',
  arrivaltime: 'arrival',
  arrivalbucket: 'arrival',
  tokens: 'tokens',
  tokendemand: 'tokens',
  demand: 'tokens',
  priority: 'priority',
  deadline: 'deadline',
  deadlinebucket: 'deadline',
  flexible: 'flexible',
  isflexible: 'flexible',
  category: 'category',
  workloadcategory: 'category',
  type: 'category',
  failureprobability: 'failureProbability',
  failure: 'failureProbability',
  retrycount: 'retryCount',
  retries: 'retryCount',
};

interface RawTaskRecord {
  [key: string]: unknown;
}

function validateRecords(records: RawTaskRecord[], periods: number): { tasks: Task[]; errors: string[]; warnings: string[] } {
  const errors: string[] = [];
  const warnings: string[] = [];
  const tasks: Task[] = [];
  const seenIds = new Set<string>();
  const nextSuffix = new Map<string, number>();
  const maxErrors = 25;
  if (records.length > MAX_IMPORT_TASKS) {
    return {
      tasks: [],
      errors: [`Import contains ${records.length} tasks; the limit is ${MAX_IMPORT_TASKS}.`],
      warnings: [],
    };
  }
  for (let i = 0; i < records.length; i++) {
    if (errors.length >= maxErrors) {
      errors.push(`Too many validation errors; stopped after ${maxErrors}.`);
      break;
    }
    const rec = records[i] ?? {};
    const label = `Row ${i + 1}`;
    const recErrors: string[] = [];

    const arrivalRaw = rec.arrival === undefined ? rec.arrivalTime : rec.arrival;
    const arrival = typeof arrivalRaw === 'number' ? arrivalRaw : Number(String(arrivalRaw ?? '').trim());
    if (arrivalRaw == null || String(arrivalRaw).trim() === '' || !Number.isFinite(arrival)) {
      recErrors.push('arrival must be a number');
    } else if (!Number.isInteger(arrival) || arrival < 0 || arrival >= periods) {
      recErrors.push(`arrival must be an integer between 0 and ${periods - 1}`);
    }

    const tokensRaw = rec.tokens;
    const tokens = typeof tokensRaw === 'number' ? tokensRaw : Number(String(tokensRaw ?? '').trim());
    if (tokensRaw === undefined || tokensRaw === '' || !Number.isFinite(tokens)) {
      recErrors.push('tokens must be a number');
    } else if (!Number.isInteger(tokens) || tokens <= 0 || tokens > 10_000_000) {
      recErrors.push('tokens must be an integer between 1 and 10,000,000');
    }

    const priorityRaw = rec.priority === undefined || rec.priority === '' ? 2 : Number(rec.priority);
    if (!Number.isInteger(priorityRaw) || !PRIORITY_VALUES.has(priorityRaw)) {
      recErrors.push('priority must be an integer from 1 to 5');
    }

    const deadlineRaw = rec.deadline;
    const deadline = typeof deadlineRaw === 'number' ? deadlineRaw : Number(String(deadlineRaw ?? '').trim());
    if (deadlineRaw == null || String(deadlineRaw).trim() === '' || !Number.isFinite(deadline)) {
      recErrors.push('deadline must be a number');
    } else if (!Number.isInteger(deadline) || deadline < 0 || deadline >= periods) {
      recErrors.push(`deadline must be an integer between 0 and ${periods - 1}`);
    } else if (Number.isInteger(arrival) && deadline < arrival) {
      recErrors.push('deadline must not be earlier than arrival');
    }

    let flexible = false;
    if (rec.flexible === undefined || rec.flexible === '') {
      flexible = priorityRaw < 4;
    } else if (typeof rec.flexible === 'boolean') {
      flexible = rec.flexible;
    } else {
      const parsed = parseBool(String(rec.flexible));
      if (parsed === null) recErrors.push('flexible must be a boolean (true/false)');
      else flexible = parsed;
    }
    if (flexible && Number.isInteger(priorityRaw) && priorityRaw >= 4) {
      recErrors.push('urgent tasks (priority 4-5) cannot be marked flexible');
    }

    const categoryRaw = rec.category === undefined || rec.category === '' ? 'Document processing' : String(rec.category).trim();
    const category = CATEGORIES.find((c) => c.toLowerCase() === categoryRaw.toLowerCase());
    if (!category) {
      recErrors.push(`category must be one of: ${CATEGORIES.join(', ')}`);
    }

    let failureProbability = 0.05;
    if (rec.failureProbability !== undefined && rec.failureProbability !== '') {
      const fp = Number(rec.failureProbability);
      if (!Number.isFinite(fp) || fp < 0 || fp > 1) recErrors.push('failureProbability must be between 0 and 1');
      else failureProbability = fp;
    }
    let retryCount = 0;
    if (rec.retryCount !== undefined && rec.retryCount !== '') {
      const rc = Number(rec.retryCount);
      if (!Number.isInteger(rc) || rc < 0 || rc > 10) recErrors.push('retryCount must be an integer from 0 to 10');
      else retryCount = rc;
    }

    let id = rec.id === undefined || rec.id === '' ? `T-${String(i + 1).padStart(5, '0')}` : String(rec.id).trim();
    if (!id) recErrors.push('id cannot be blank');
    if (id.length > 64) {
      recErrors.push('id must be 64 characters or fewer');
    }
    if (seenIds.has(id)) {
      const base = id;
      let n = nextSuffix.get(base) ?? 2;
      while (seenIds.has(`${base}-${n}`)) n++;
      nextSuffix.set(base, n + 1);
      id = `${base}-${n}`;
      warnings.push(`${label}: duplicate id "${base}" renamed to "${id}".`);
    }

    if (recErrors.length > 0) {
      errors.push(`${label}: ${recErrors.join('; ')}.`);
      continue;
    }
    seenIds.add(id);
    tasks.push({
      id,
      index: tasks.length,
      arrivalTime: arrival,
      tokens,
      priority: priorityRaw as TaskPriority,
      deadline,
      flexible,
      category: category as WorkloadCategory,
      status: 'pending',
      retryCount,
      failureProbability,
    });
  }
  return { tasks: errors.length ? [] : tasks, errors, warnings };
}

/**
 * Parse and validate a workload file. CSV header: arrival,tokens,priority,deadline,flexible,category
 * (optional: id, failureProbability, retryCount). JSON: array of task objects or { tasks: [...] }.
 * Never evaluates content; no HTML is rendered from imported fields.
 */
export function parseWorkloadFile(filename: string, text: string, periods: number): ImportResult {
  const lower = filename.toLowerCase();
  if (text.length > MAX_IMPORT_BYTES) {
    return { ok: false, tasks: [], errors: [`File exceeds the ${(MAX_IMPORT_BYTES / 1_000_000).toFixed(0)} MB import limit.`], warnings: [], format: 'unknown' };
  }
  if (text.trim() === '') {
    return { ok: false, tasks: [], errors: ['File is empty.'], warnings: [], format: 'unknown' };
  }
  const format: ImportResult['format'] = lower.endsWith('.json') ? 'json' : lower.endsWith('.csv') ? 'csv' : text.trimStart().startsWith('{') || text.trimStart().startsWith('[') ? 'json' : 'csv';

  if (format === 'json') {
    let parsed: unknown;
    try {
      parsed = JSON.parse(text);
    } catch (err) {
      return { ok: false, tasks: [], errors: [`Invalid JSON: ${err instanceof Error ? err.message : String(err)}`], warnings: [], format };
    }
    let list: unknown;
    if (Array.isArray(parsed)) list = parsed;
    else if (parsed && typeof parsed === 'object' && Array.isArray((parsed as { tasks?: unknown }).tasks)) list = (parsed as { tasks: unknown[] }).tasks;
    else return { ok: false, tasks: [], errors: ['JSON must be an array of tasks or an object with a "tasks" array.'], warnings: [], format };
    const arr = list as unknown[];
    if (arr.length === 0) return { ok: false, tasks: [], errors: ['JSON workload contains no tasks.'], warnings: [], format };
    const records: RawTaskRecord[] = [];
    for (let i = 0; i < arr.length; i++) {
      const item = arr[i];
      if (!item || typeof item !== 'object' || Array.isArray(item)) {
        return { ok: false, tasks: [], errors: [`Row ${i + 1}: expected a task object.`], warnings: [], format };
      }
      if (Object.values(item).some((v) => v != null && typeof v === 'object')) {
        return { ok: false, tasks: [], errors: [`Row ${i + 1}: expected scalar task fields.`], warnings: [], format };
      }
      const row = item as Record<string, unknown>;
      for (const key of ['arrival', 'arrivalTime', 'tokens', 'deadline', 'priority', 'retryCount', 'failureProbability']) {
        if (key in row && typeof row[key] !== 'number' && typeof row[key] !== 'string') {
          return { ok: false, tasks: [], errors: [`Row ${i + 1}: invalid numeric field ${key}.`], warnings: [], format };
        }
      }
      records.push(item as RawTaskRecord);
    }
    const res = validateRecords(records, periods);
    return { ok: res.errors.length === 0, tasks: res.tasks, errors: res.errors, warnings: res.warnings, format };
  }

  // CSV
  let rows: string[][];
  try {
    rows = parseCsvRows(text);
  } catch (err) {
    return { ok: false, tasks: [], errors: [err instanceof Error ? err.message : String(err)], warnings: [], format };
  }
  if (rows.length < 2) return { ok: false, tasks: [], errors: ['CSV must contain a header row and at least one task row.'], warnings: [], format };
  const header = (rows[0] ?? []).map((h) => HEADER_ALIASES[normalizeHeader(h)] ?? normalizeHeader(h));
  if (new Set(header).size !== header.length) {
    return { ok: false, tasks: [], errors: ['CSV header contains duplicate columns.'], warnings: [], format };
  }
  if (!header.includes('arrival') || !header.includes('tokens') || !header.includes('deadline')) {
    return { ok: false, tasks: [], errors: ['CSV header must include at least: arrival, tokens, deadline.'], warnings: [], format };
  }
  const records: RawTaskRecord[] = [];
  for (let r = 1; r < rows.length; r++) {
    const row = rows[r] ?? [];
    if (row.every((c) => c.trim() === '')) continue;
    if (row.length !== header.length) {
      return { ok: false, tasks: [], errors: [`Row ${r}: expected ${header.length} columns, found ${row.length}.`], warnings: [], format };
    }
    const rec: RawTaskRecord = {};
    header.forEach((h, idx) => {
      rec[h] = (row[idx] ?? '').trim();
    });
    records.push(rec);
  }
  if (records.length === 0) return { ok: false, tasks: [], errors: ['CSV contains no task rows.'], warnings: [], format };
  const res = validateRecords(records, periods);
  return { ok: res.errors.length === 0, tasks: res.tasks, errors: res.errors, warnings: res.warnings, format };
}

export function tasksToJson(tasks: Task[]): string {
  return JSON.stringify({ tasks }, null, 2);
}
