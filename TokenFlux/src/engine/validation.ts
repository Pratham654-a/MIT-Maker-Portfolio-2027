import { APP_VERSION, ENGINE_VERSION } from './version';
import { safeCsvCell } from './export';

/**
 * Local structural output validation engine. Pure, deterministic, no eval/new Function,
 * no network. Validates JSON text against declarative schema/rule criteria and reports
 * structural problems and suggested corrections. Structural validation never establishes
 * factual accuracy, semantic correctness or hallucination detection.
 */

export const VALIDATION_DISCLAIMER =
  'Structural validation does not establish factual accuracy, semantic correctness or hallucination detection.';

export const MAX_VALIDATION_INPUT_CHARS = 200_000;
export const MAX_VALIDATION_DEPTH = 32;
export const MAX_VALIDATION_NODES = 50_000;
export const MAX_VALIDATION_RULES = 60;
export const MAX_VALIDATION_MESSAGES_PER_RULE = 25;
export const MAX_PATTERN_LENGTH = 120;

export type FieldValueType = 'string' | 'number' | 'integer' | 'boolean' | 'array' | 'object' | 'date' | 'any';
export type DateFormatId = 'YYYY-MM-DD' | 'YYYY-MM' | 'YYYY-MM-DDTHH:mm:ssZ';

export type ValidationRuleType =
  | 'required-field'
  | 'field-type'
  | 'numeric-range'
  | 'length-range'
  | 'allowed-values'
  | 'pattern'
  | 'required-keyword'
  | 'forbidden-keyword'
  | 'date-format'
  | 'unique-field'
  | 'array-length'
  | 'computed-field'
  | 'field-comparison'
  | 'date-order'
  | 'source-match';

export type ComparisonOperator = 'equals' | 'not-equals' | 'less-than' | 'less-than-or-equal' | 'greater-than' | 'greater-than-or-equal';

export interface ComputedOperand {
  /** Dot path to a numeric field. Wildcards are aligned to the target scope or summed. */
  path: string;
  /** Optional multiplicative constant (default 1). */
  factor?: number;
  /** Optional sign multiplier (default 1). */
  sign?: 1 | -1;
}

export interface ValidationRule {
  id: string;
  type: ValidationRuleType;
  label?: string;
  /** Dot path, optionally with array wildcard `items[*].sku` or index `items[0].sku`. Omit for document-level keyword rules. */
  path?: string;
  /** For field-type. */
  valueType?: FieldValueType;
  /** For numeric-range (min/max value) or array-length (min/max items). */
  min?: number;
  max?: number;
  /** For allowed-values. */
  allowedValues?: string[];
  /** For pattern (JavaScript regular expression source without flags). */
  pattern?: string;
  /** For required/forbidden keyword rules. */
  keywords?: string[];
  /** For date-format. */
  dateFormat?: DateFormatId;
  caseSensitive?: boolean;
  enabled?: boolean;
  /** For computed-field: arithmetic over declared operands, compared with a target path. */
  operation?: 'sum' | 'product';
  operands?: ComputedOperand[];
  /** Target path for computed-field (defaults to `path` when omitted) and the end date for date-order. */
  targetPath?: string;
  /** Absolute tolerance for numeric comparisons (default 1e-6). */
  tolerance?: number;
  /** Relative tolerance: allowed error also includes this fraction of |expected| (default 0). */
  relativeTolerance?: number;
  /** For field-comparison: right-hand path or literal value compared with `path`. */
  comparePath?: string;
  operator?: ComparisonOperator;
  compareValue?: string | number | boolean;
  /** For date-order: whether equal dates are allowed (default true). */
  allowEqual?: boolean;
  /** For source-match: source corpus supplied inline or resolved from the document. */
  sourceText?: string;
  sourcePath?: string;
}

export interface ValidationPreset {
  id: string;
  name: string;
  description: string;
  exampleValid: string;
  exampleInvalid: string;
  rules: ValidationRule[];
}

export interface RuleFailure {
  path: string;
  message: string;
  suggestion: string;
}

export interface RuleResult {
  ruleId: string;
  type: ValidationRuleType;
  label: string;
  target: string;
  passed: boolean;
  checked: number;
  failed: number;
  reasons: RuleFailure[];
  truncated: boolean;
  skipped: boolean;
  skipReason?: string;
}

export interface ValidationReport {
  app: string;
  appVersion: string;
  engineVersion: string;
  rulesVersion: 1;
  validJson: boolean;
  jsonError: string | null;
  inputChars: number;
  limits: {
    maxInputChars: number;
    maxDepth: number;
    maxNodes: number;
    maxRules: number;
    maxMessagesPerRule: number;
  };
  structure: {
    rootType: string;
    nodeCount: number;
    maxDepth: number;
    duplicateKeyNote: string;
    unsafeKeyPaths: string[];
  } | null;
  summary: {
    totalRules: number;
    passedRules: number;
    failedRules: number;
    skippedRules: number;
    totalChecks: number;
    passedChecks: number;
    failedChecks: number;
    rulePassRate: number | null;
    checkPassRate: number | null;
    passRate: number | null;
    failedReasons: number;
  };
  ruleResults: RuleResult[];
  failedRules: RuleResult[];
  suggestedCorrections: string[];
  reviewStatus: 'structurally-valid' | 'structurally-invalid' | 'invalid-json' | 'not-run';
  disclaimer: string;
  redactionNote: string;
  /** Parsed document is kept only in memory on the report object; exports omit it unless explicitly requested. */
  document?: unknown;
}

// ---------------------------------------------------------------------------
// Safe guard helpers
// ---------------------------------------------------------------------------

const own = Object.prototype.hasOwnProperty;

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

function typeName(v: unknown): string {
  if (v === null) return 'null';
  if (Array.isArray(v)) return 'array';
  return typeof v;
}

/** Scan raw JSON text for nesting depth before parsing (string/escape aware). */
export function scanJsonDepth(text: string): { maxDepth: number; exceeded: boolean; unclosedString: boolean } {
  let depth = 0;
  let maxDepth = 0;
  let inString = false;
  let escaped = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (inString) {
      if (escaped) escaped = false;
      else if (ch === '\\') escaped = true;
      else if (ch === '"') inString = false;
      continue;
    }
    if (ch === '"') inString = true;
    else if (ch === '{' || ch === '[') {
      depth++;
      if (depth > maxDepth) maxDepth = depth;
      if (maxDepth > MAX_VALIDATION_DEPTH + 8) return { maxDepth, exceeded: true, unclosedString: false };
    } else if (ch === '}' || ch === ']') {
      depth = Math.max(0, depth - 1);
    }
  }
  return { maxDepth, exceeded: maxDepth > MAX_VALIDATION_DEPTH, unclosedString: inString };
}

function walkStructure(value: unknown, path: string, depth: number, acc: { nodes: number; maxDepth: number; unsafe: string[]; exceeded: boolean }): void {
  if (acc.exceeded) return;
  acc.nodes++;
  if (acc.nodes > MAX_VALIDATION_NODES) {
    acc.exceeded = true;
    return;
  }
  if (depth > acc.maxDepth) acc.maxDepth = depth;
  if (depth > MAX_VALIDATION_DEPTH) {
    acc.exceeded = true;
    return;
  }
  if (Array.isArray(value)) {
    for (let i = 0; i < value.length; i++) {
      if (acc.exceeded) return;
      walkStructure(value[i], `${path}[${i}]`, depth + 1, acc);
    }
    return;
  }
  if (isRecord(value)) {
    for (const key of Object.keys(value)) {
      if (acc.exceeded) return;
      if (key === '__proto__' || key === 'prototype' || key === 'constructor') {
        acc.unsafe.push(path === '$' ? key : `${path}.${key}`);
        continue;
      }
      walkStructure(value[key], path === '$' ? key : `${path}.${key}`, depth + 1, acc);
    }
  }
}

/** Validate a pattern source for safety before compiling. Returns an error message or null. */
export function validatePatternSafety(pattern: string): string | null {
  if (typeof pattern !== 'string' || pattern.length === 0) return 'Pattern must be a non-empty string.';
  if (pattern.length > MAX_PATTERN_LENGTH) return `Pattern exceeds the ${MAX_PATTERN_LENGTH}-character safety limit.`;
  if (/\\(?:[1-9]|k<)/.test(pattern)) return 'Backreferences are not allowed in validation patterns.';
  if (/\)(?:[?*+]|\{\d)|\(\?[=!<]/.test(pattern)) {
    return 'Repeated groups and lookaround are not supported. Use simple character classes instead.';
  }
  // Reject nested quantifiers such as (a+)+, (a*)*, (a+){1,} which can cause catastrophic backtracking.
  if (/\((?:\\.|[^()\\])*[+*](?:\\.|[^()\\])*\)\s*(?:[+*]|\{\d+,\d*\})/.test(pattern)) {
    return 'Nested quantifier groups are rejected to prevent pathological regular expressions.';
  }
  return null;
}

function compilePattern(pattern: string): { regex: RegExp | null; error: string | null } {
  const safety = validatePatternSafety(pattern);
  if (safety) return { regex: null, error: safety };
  try {
    return { regex: new RegExp(pattern), error: null };
  } catch (err) {
    return { regex: null, error: `Invalid pattern: ${err instanceof Error ? err.message : 'compile error'}` };
  }
}

function isValidDateParts(year: number, month: number, day: number): boolean {
  if (!Number.isInteger(year) || !Number.isInteger(month) || !Number.isInteger(day)) return false;
  if (year < 1000 || year > 9999) return false;
  if (month < 1 || month > 12) return false;
  const daysInMonth = new Date(Date.UTC(year, month, 0)).getUTCDate();
  return day >= 1 && day <= daysInMonth;
}

/** Strict date-format check (regex + real calendar validation). */
export function isValidDateFormat(value: unknown, format: DateFormatId): boolean {
  if (typeof value !== 'string') return false;
  if (format === 'YYYY-MM-DD') {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
    if (!m) return false;
    return isValidDateParts(Number(m[1]), Number(m[2]), Number(m[3]));
  }
  if (format === 'YYYY-MM') {
    const m = /^(\d{4})-(\d{2})$/.exec(value);
    if (!m) return false;
    const month = Number(m[2]);
    return Number(m[1]) >= 1000 && Number(m[1]) <= 9999 && month >= 1 && month <= 12;
  }
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})Z$/.exec(value);
  if (!m) return false;
  if (!isValidDateParts(Number(m[1]), Number(m[2]), Number(m[3]))) return false;
  const hh = Number(m[4]);
  const mm = Number(m[5]);
  const ss = Number(m[6]);
  return hh <= 23 && mm <= 59 && ss <= 59;
}

// ---------------------------------------------------------------------------
// Path resolution (own-property only, wildcard support)
// ---------------------------------------------------------------------------

interface ResolvedValue {
  path: string;
  exists: boolean;
  value: unknown;
}

interface PathSegment {
  key: string;
  mode: 'prop' | 'wildcard' | 'index';
  index: number;
}

function parsePath(path: string): PathSegment[] | null {
  if (typeof path !== 'string' || path.trim() === '') return null;
  const tokens = path.split('.');
  const segments: PathSegment[] = [];
  for (const token of tokens) {
    if (token === '') return null;
    const wildcard = /^([A-Za-z0-9_$-]+)\[\*\]$/.exec(token);
    if (wildcard) {
      segments.push({ key: wildcard[1]!, mode: 'wildcard', index: -1 });
      continue;
    }
    const indexed = /^([A-Za-z0-9_$-]+)\[(\d+)\]$/.exec(token);
    if (indexed) {
      segments.push({ key: indexed[1]!, mode: 'index', index: Number(indexed[2]) });
      continue;
    }
    if (!/^[A-Za-z0-9_$-]+$/.test(token)) return null;
    segments.push({ key: token, mode: 'prop', index: -1 });
  }
  return segments;
}

function resolvePath(doc: unknown, path: string): { ok: true; results: ResolvedValue[]; hasWildcard: boolean } | { ok: false; error: string } {
  const segments = parsePath(path);
  if (!segments) return { ok: false, error: `Invalid path "${path}" (use dot notation with optional [*] or [n] index).` };
  const hasWildcard = segments.some((s) => s.mode === 'wildcard');
  let current: ResolvedValue[] = [{ path: '$', exists: true, value: doc }];
  for (const seg of segments) {
    const next: ResolvedValue[] = [];
    // A token like `lineItems[*]` or `lineItems[0]` carries BOTH a property name
    // (`seg.key`) and an array access mode, so every segment first resolves the
    // named own property on its parent object and only then applies the access.
    const propPath = (p: string): string => (p === '$' ? seg.key : `${p}.${seg.key}`);
    if (seg.mode === 'prop') {
      for (const cur of current) {
        const path = propPath(cur.path);
        if (cur.exists && isRecord(cur.value) && own.call(cur.value, seg.key)) {
          next.push({ path, exists: true, value: cur.value[seg.key] });
        } else {
          next.push({ path, exists: false, value: undefined });
        }
      }
    } else if (seg.mode === 'index') {
      for (const cur of current) {
        const indexedPath = `${propPath(cur.path)}[${seg.index}]`;
        if (cur.exists && isRecord(cur.value) && own.call(cur.value, seg.key)) {
          const container = cur.value[seg.key];
          if (Array.isArray(container) && seg.index >= 0 && seg.index < container.length) {
            next.push({ path: indexedPath, exists: true, value: container[seg.index] });
          } else {
            next.push({ path: indexedPath, exists: false, value: undefined });
          }
        } else {
          next.push({ path: indexedPath, exists: false, value: undefined });
        }
      }
    } else {
      for (const cur of current) {
        const basePath = propPath(cur.path);
        const container = cur.exists && isRecord(cur.value) && own.call(cur.value, seg.key)
          ? cur.value[seg.key] : undefined;
        if (!Array.isArray(container) || !container.length) {
          // Preserve a missing branch even when another parent has children.
          next.push({ path: basePath, exists: false, value: undefined });
          continue;
        }
        for (let i = 0; i < container.length; i++) {
          next.push({ path: `${basePath}[${i}]`, exists: true, value: container[i] });
        }
      }
    }
    current = next;
  }
  return { ok: true, results: current, hasWildcard };
}

function collectStringValues(value: unknown, out: string[] = [], depth = 0): string[] {
  if (depth > MAX_VALIDATION_DEPTH) return out;
  if (typeof value === 'string') out.push(value);
  else if (Array.isArray(value)) for (const item of value) collectStringValues(item, out, depth + 1);
  else if (isRecord(value)) {
    for (const key of Object.keys(value)) {
      if (key === '__proto__' || key === 'prototype' || key === 'constructor') continue;
      collectStringValues(value[key], out, depth + 1);
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Rule metadata / labels
// ---------------------------------------------------------------------------

export const RULE_TYPE_LABELS: Record<ValidationRuleType, string> = {
  'required-field': 'Required field',
  'field-type': 'Field type',
  'numeric-range': 'Numeric range',
  'length-range': 'Length range',
  'allowed-values': 'Allowed values',
  pattern: 'Pattern match',
  'required-keyword': 'Required keyword',
  'forbidden-keyword': 'Forbidden keyword',
  'date-format': 'Date format',
  'unique-field': 'Unique field',
  'array-length': 'Array length',
  'computed-field': 'Computed field',
  'field-comparison': 'Field comparison',
  'date-order': 'Date order',
  'source-match': 'Source match',
};

export function describeRule(rule: ValidationRule): string {
  const path = rule.path ? rule.path : '(document)';
  switch (rule.type) {
    case 'required-field':
      return `Required field: ${path}`;
    case 'field-type':
      return `Field type: ${path} must be ${rule.valueType ?? 'any'}`;
    case 'numeric-range': {
      const lo = rule.min !== undefined ? `≥ ${rule.min}` : '';
      const hi = rule.max !== undefined ? `≤ ${rule.max}` : '';
      return `Numeric range: ${path} ${[lo, hi].filter(Boolean).join(' and ')}`;
    }
    case 'length-range': {
      const lo = rule.min !== undefined ? `min ${rule.min}` : '';
      const hi = rule.max !== undefined ? `max ${rule.max}` : '';
      return `Length: ${path} ${[lo, hi].filter(Boolean).join(', ')}`;
    }
    case 'allowed-values':
      return `Allowed values for ${path}: ${(rule.allowedValues ?? []).join(', ')}`;
    case 'pattern':
      return `Pattern for ${path}: ${rule.pattern ?? ''}`;
    case 'required-keyword':
      return `Required keyword(s) in ${path}: ${(rule.keywords ?? []).join(', ')}`;
    case 'forbidden-keyword':
      return `Forbidden keyword(s) in ${path}: ${(rule.keywords ?? []).join(', ')}`;
    case 'date-format':
      return `Date format for ${path}: ${rule.dateFormat ?? 'YYYY-MM-DD'}`;
    case 'unique-field':
      return `Unique values for ${path}`;
    case 'array-length':
      return `Array length for ${path}: ${[rule.min !== undefined ? `min ${rule.min}` : '', rule.max !== undefined ? `max ${rule.max}` : ''].filter(Boolean).join(', ')}`;
    case 'computed-field': {
      const op = rule.operation ?? 'sum';
      return `Computed ${op} equals ${rule.targetPath || path}${rule.operands?.length ? ` (${rule.operands.map((o) => o.path).join(` ${op === 'sum' ? '+' : '×'} `)})` : ''}`;
    }
    case 'field-comparison':
      return `Compare ${path} ${rule.operator ?? 'equals'} ${rule.comparePath ? rule.comparePath : String(rule.compareValue ?? '')}`;
    case 'date-order':
      return `Date order: ${path} ${rule.allowEqual === false ? '<' : '≤'} ${rule.targetPath ?? '(missing target)'}`;
    case 'source-match':
      return `Source traceability: ${path} appears in ${rule.sourcePath ? rule.sourcePath : 'declared source text'}`;
  }
}

function ruleTarget(rule: ValidationRule): string {
  if (rule.type === 'computed-field' && rule.targetPath) return rule.targetPath;
  if (rule.type === 'date-order') return `${rule.path ?? ''} → ${rule.targetPath ?? ''}`;
  if (rule.type === 'field-comparison') return `${rule.path ?? ''} ${rule.operator ?? 'equals'} ${rule.comparePath ?? String(rule.compareValue ?? '')}`;
  if (rule.type === 'source-match') return rule.path ? `${rule.path} in ${rule.sourcePath ?? '(inline source text)'}` : '(document text values)';
  return rule.path ? rule.path : '(document text values)';
}

function keywordsOf(rule: ValidationRule): string[] {
  return (rule.keywords ?? []).filter((k): k is string => typeof k === 'string' && k.length > 0).slice(0, 50);
}

// ---------------------------------------------------------------------------
// Advanced deterministic checks (computed fields, cross-field comparison,
// date ordering and source traceability) - all declarative, no eval.
// ---------------------------------------------------------------------------

function numbersWithinTolerance(actual: number, expected: number, tolerance = 1e-6, relativeTolerance = 0): boolean {
  if (!Number.isFinite(actual) || !Number.isFinite(expected)) return false;
  const abs = Number.isFinite(tolerance) ? Math.max(0, tolerance) : 1e-6;
  const rel = Number.isFinite(relativeTolerance) ? Math.max(0, relativeTolerance) : 0;
  return Math.abs(actual - expected) <= abs + rel * Math.abs(expected) + 1e-12;
}

function parseComparableDate(value: unknown): number | null {
  if (typeof value !== 'string') return null;
  if (isValidDateFormat(value, 'YYYY-MM-DDTHH:mm:ssZ')) {
    const ms = Date.parse(value);
    return Number.isFinite(ms) ? ms : null;
  }
  if (isValidDateFormat(value, 'YYYY-MM-DD')) {
    const [y, m, d] = value.split('-').map(Number);
    return Date.UTC(y!, m! - 1, d!);
  }
  if (isValidDateFormat(value, 'YYYY-MM')) {
    const [y, m] = value.split('-').map(Number);
    return Date.UTC(y!, m! - 1, 1);
  }
  return null;
}

interface ScalarLeaf {
  path: string;
  value: string | number | boolean | null;
}

function collectScalarLeaves(value: unknown, path: string, out: ScalarLeaf[], depth = 0): void {
  if (out.length >= 1000 || depth > MAX_VALIDATION_DEPTH) return;
  if (value === null || typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') {
    out.push({ path, value });
  } else if (Array.isArray(value)) {
    for (let i = 0; i < value.length && out.length < 1000; i++) collectScalarLeaves(value[i], `${path}[${i}]`, out, depth + 1);
  } else if (isRecord(value)) {
    for (const key of Object.keys(value)) {
      if (key === '__proto__' || key === 'prototype' || key === 'constructor') continue;
      collectScalarLeaves(value[key], `${path}.${key}`, out, depth + 1);
      if (out.length >= 1000) break;
    }
  }
}

function sourceCorpusFromValues(values: unknown[]): string {
  const leaves: ScalarLeaf[] = [];
  for (const v of values) collectScalarLeaves(v, '$', leaves);
  return leaves
    .filter((l) => l.value !== null)
    .map((l) => String(l.value))
    .join('\n');
}

function extractSourceNumbers(corpus: string): number[] {
  const out: number[] = [];
  const re = /-?\d[\d,]*(?:\.\d+)?/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(corpus)) !== null && out.length < 5000) {
    const n = Number(m[0].replace(/,/g, ''));
    if (Number.isFinite(n)) out.push(n);
  }
  return out;
}

function scopedPathForTarget(path: string, targetPath: string): string {
  const indices = [...targetPath.matchAll(/\[(\d+)\]/g)].map((m) => m[1]!);
  if (indices.length === 0) return path;
  let i = 0;
  return path.replace(/\[\*\]/g, (match) => (i < indices.length ? `[${indices[i++]}]` : match));
}

function compareScalarValues(
  left: unknown,
  right: unknown,
  operator: ComparisonOperator,
  tolerance: number,
  relativeTolerance: number,
  caseSensitive: boolean,
): { ok: boolean; detail?: string } {
  if (typeof left === 'number' && typeof right === 'number' && Number.isFinite(left) && Number.isFinite(right)) {
    if (operator === 'equals') return { ok: numbersWithinTolerance(left, right, tolerance, relativeTolerance) };
    if (operator === 'not-equals') return { ok: !numbersWithinTolerance(left, right, tolerance, relativeTolerance) };
    if (operator === 'less-than') return { ok: left < right };
    if (operator === 'less-than-or-equal') return { ok: left <= right };
    if (operator === 'greater-than') return { ok: left > right };
    return { ok: left >= right };
  }
  if (typeof left === 'string' && typeof right === 'string') {
    const a = caseSensitive ? left : left.toLowerCase();
    const b = caseSensitive ? right : right.toLowerCase();
    switch (operator) {
      case 'equals':
        return { ok: a === b };
      case 'not-equals':
        return { ok: a !== b };
      case 'less-than':
        return { ok: a < b };
      case 'less-than-or-equal':
        return { ok: a <= b };
      case 'greater-than':
        return { ok: a > b };
      default:
        return { ok: a >= b };
    }
  }
  if (typeof left === 'boolean' && typeof right === 'boolean') {
    if (operator === 'equals') return { ok: left === right };
    if (operator === 'not-equals') return { ok: left !== right };
    return { ok: false, detail: 'ordering operators are not defined for booleans' };
  }
  if (left === null || right === null) {
    if (operator === 'equals') return { ok: left === right };
    if (operator === 'not-equals') return { ok: left !== right };
  }
  return { ok: false, detail: `cannot compare ${typeName(left)} with ${typeName(right)}` };
}

// ---------------------------------------------------------------------------
// Rule evaluation
// ---------------------------------------------------------------------------

interface RuleEvalContext {
  doc: unknown;
  allStrings: string[];
}

function evaluateRule(rule: ValidationRule, ctx: RuleEvalContext): RuleResult {
  const base: RuleResult = {
    ruleId: rule.id,
    type: rule.type,
    label: rule.label?.trim() || describeRule(rule),
    target: ruleTarget(rule),
    passed: true,
    checked: 0,
    failed: 0,
    reasons: [],
    truncated: false,
    skipped: false,
  };
  const fail = (path: string, message: string, suggestion: string): void => {
    base.failed++;
    if (base.reasons.length < MAX_VALIDATION_MESSAGES_PER_RULE) base.reasons.push({ path, message, suggestion });
    else base.truncated = true;
  };

  const needPath = rule.type !== 'required-keyword' && rule.type !== 'forbidden-keyword';
  if (needPath && (!rule.path || rule.path.trim() === '')) {
    base.passed = false;
    base.checked = 1;
    fail('$', 'Rule has no target path.', 'Set a path such as "invoice.totalAmount".');
    return base;
  }

  // Keyword rules may omit a path (search all string values) or target a path.
  if (rule.type === 'required-keyword' || rule.type === 'forbidden-keyword') {
    const keywords = keywordsOf(rule);
    if (keywords.length === 0) {
      base.passed = false;
      base.checked = 1;
      fail('$', 'Rule has no keywords.', 'Add at least one keyword.');
      return base;
    }
    const caseSensitive = rule.caseSensitive === true;
    let haystack: string[];
    if (rule.path && rule.path.trim() !== '') {
      const resolved = resolvePath(ctx.doc, rule.path);
      if (!resolved.ok) {
        base.passed = false;
        base.checked = 1;
        fail('$', resolved.error, 'Fix the path syntax.');
        return base;
      }
      haystack = [];
      for (const r of resolved.results) {
        if (r.exists) {
          if (typeof r.value === 'string') haystack.push(r.value);
          else if (rule.type === 'forbidden-keyword') collectStringValues(r.value, haystack);
        }
      }
      if (haystack.length === 0 && rule.type === 'forbidden-keyword') {
        return { ...base, skipped: true, skipReason: 'No matching string values.' };
      }
    } else {
      haystack = ctx.allStrings;
    }
    const joined = haystack.join('\n');
    const searchText = caseSensitive ? joined : joined.toLowerCase();
    for (const kw of keywords) {
      base.checked++;
      const needle = caseSensitive ? kw : kw.toLowerCase();
      const found = searchText.includes(needle);
      if (rule.type === 'required-keyword' && !found) {
        fail(rule.path || '$', `Missing required keyword "${kw}".`, `Include the keyword "${kw}" in ${ruleTarget(rule)}.`);
      } else if (rule.type === 'forbidden-keyword' && found) {
        fail(rule.path || '$', `Contains forbidden keyword "${kw}".`, `Remove the forbidden keyword "${kw}" from ${ruleTarget(rule)}.`);
      }
    }
    base.passed = base.failed === 0;
    return base;
  }

  const resolved = resolvePath(ctx.doc, rule.path!);
  if (!resolved.ok) {
    base.passed = false;
    base.checked = 1;
    fail('$', resolved.error, 'Use dot notation with optional [*] or [n] array access.');
    return base;
  }
  const targets = resolved.results;

  switch (rule.type) {
    case 'required-field': {
      base.checked = targets.length;
      for (const t of targets) {
        const missing = !t.exists || t.value === undefined || t.value === null || (typeof t.value === 'string' && t.value.trim() === '');
        if (missing) fail(t.path, 'Missing required field or empty value.', `Provide a non-empty value for "${t.path}".`);
      }
      break;
    }
    case 'field-type': {
      const expected = rule.valueType ?? 'any';
      const present = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = present.length;
      for (const t of present) {
        let ok = true;
        switch (expected) {
          case 'any':
            ok = true;
            break;
          case 'string':
            ok = typeof t.value === 'string';
            break;
          case 'number':
            ok = typeof t.value === 'number' && Number.isFinite(t.value);
            break;
          case 'integer':
            ok = typeof t.value === 'number' && Number.isInteger(t.value);
            break;
          case 'boolean':
            ok = typeof t.value === 'boolean';
            break;
          case 'array':
            ok = Array.isArray(t.value);
            break;
          case 'object':
            ok = isRecord(t.value);
            break;
          case 'date':
            ok = isValidDateFormat(t.value, rule.dateFormat ?? 'YYYY-MM-DD');
            break;
        }
        if (!ok) {
          fail(
            t.path,
            `Expected type ${expected} but found ${typeName(t.value)}.`,
            expected === 'number' && typeof t.value === 'string'
              ? `Convert "${t.path}" to a numeric value (for example remove quotes and separators) or correct the field.`
              : expected === 'array'
                ? `Wrap the value of "${t.path}" in an array or correct the field type.`
                : expected === 'date'
                  ? `Format "${t.path}" as ${rule.dateFormat ?? 'YYYY-MM-DD'}.`
                  : `Change "${t.path}" to a ${expected} value or correct the schema expectation.`,
          );
        }
      }
      break;
    }
    case 'numeric-range': {
      const { min, max } = rule;
      if ((min !== undefined && !Number.isFinite(min)) || (max !== undefined && !Number.isFinite(max))) {
        fail('$', 'Rule has a non-finite numeric bound.', 'Use finite numeric min/max values.');
        base.checked = 1;
        break;
      }
      if (min !== undefined && max !== undefined && min > max) {
        fail('$', 'Rule has min greater than max.', 'Set min ≤ max.');
        base.checked = 1;
        break;
      }
      const present = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = present.length;
      for (const t of present) {
        if (typeof t.value !== 'number' || !Number.isFinite(t.value)) {
          fail(t.path, `Expected a finite number for numeric range check but found ${typeName(t.value)}.`, `Provide "${t.path}" as a number.`);
          continue;
        }
        if (min !== undefined && t.value < min) {
          fail(t.path, `Value is below the minimum ${min}.`, `Increase "${t.path}" to at least ${min}.`);
        }
        if (max !== undefined && t.value > max) {
          fail(t.path, `Value is above the maximum ${max}.`, `Reduce "${t.path}" to at most ${max}.`);
        }
      }
      break;
    }
    case 'length-range': {
      const { min, max } = rule;
      if (min !== undefined && max !== undefined && min > max) {
        fail('$', 'Rule has min greater than max.', 'Set min ≤ max.');
        base.checked = 1;
        break;
      }
      const present = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = present.length;
      for (const t of present) {
        if (typeof t.value !== 'string' && !Array.isArray(t.value)) {
          fail(t.path, `Expected a string or array for length check but found ${typeName(t.value)}.`, `Provide "${t.path}" as text or an array.`);
          continue;
        }
        const len = t.value.length;
        if (min !== undefined && len < min) {
          fail(t.path, `Length ${len} is below the minimum ${min}.`, `Extend "${t.path}" to at least ${min} ${typeof t.value === 'string' ? 'characters' : 'items'}.`);
        }
        if (max !== undefined && len > max) {
          fail(t.path, `Length ${len} is above the maximum ${max}.`, `Shorten "${t.path}" to at most ${max} ${typeof t.value === 'string' ? 'characters' : 'items'}.`);
        }
      }
      break;
    }
    case 'array-length': {
      const { min, max } = rule;
      if (min !== undefined && max !== undefined && min > max) {
        fail('$', 'Rule has min greater than max.', 'Set min ≤ max.');
        base.checked = 1;
        break;
      }
      const present = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = present.length;
      for (const t of present) {
        if (!Array.isArray(t.value)) {
          fail(t.path, `Expected an array but found ${typeName(t.value)}.`, `Provide "${t.path}" as an array.`);
          continue;
        }
        if (min !== undefined && t.value.length < min) {
          fail(t.path, `Array has ${t.value.length} item(s), below the minimum ${min}.`, `Add at least ${Math.max(0, min - t.value.length)} item(s) to "${t.path}".`);
        }
        if (max !== undefined && t.value.length > max) {
          fail(t.path, `Array has ${t.value.length} item(s), above the maximum ${max}.`, `Remove at least ${t.value.length - max} item(s) from "${t.path}".`);
        }
      }
      break;
    }
    case 'allowed-values': {
      const allowed = (rule.allowedValues ?? []).filter((v): v is string => typeof v === 'string').slice(0, 100);
      if (allowed.length === 0) {
        fail('$', 'Rule has no allowed values.', 'Provide at least one allowed value.');
        base.checked = 1;
        break;
      }
      const present = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = present.length;
      for (const t of present) {
        if (typeof t.value === 'object') {
          fail(t.path, `Expected a scalar value but found ${typeName(t.value)}.`, `Use one of: ${allowed.join(', ')}.`);
          continue;
        }
        const s = String(t.value);
        const ok = allowed.includes(s);
        if (!ok) fail(t.path, 'Value is not in the allowed set.', `Set "${t.path}" to one of: ${allowed.join(', ')}.`);
      }
      break;
    }
    case 'pattern': {
      const compiled = compilePattern(rule.pattern ?? '');
      if (!compiled.regex) {
        fail('$', `Invalid or unsafe rule pattern: ${compiled.error}`, 'Use a short, simple regular expression without nested quantifiers.');
        base.checked = 1;
        break;
      }
      const present = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = present.length;
      for (const t of present) {
        if (typeof t.value !== 'string') {
          fail(t.path, `Expected a string for pattern check but found ${typeName(t.value)}.`, `Provide "${t.path}" as a string.`);
          continue;
        }
        if (t.value.length > 10_000) {
          fail(t.path, 'String is too long for pattern checking (10,000 character limit).', `Shorten "${t.path}" before applying a pattern rule.`);
          continue;
        }
        if (!compiled.regex.test(t.value)) {
          fail(t.path, 'Value does not match the required pattern.', `Reformat "${t.path}" to match /${rule.pattern}/.`);
        }
      }
      break;
    }
    case 'date-format': {
      const format = rule.dateFormat ?? 'YYYY-MM-DD';
      const present = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = present.length;
      for (const t of present) {
        if (typeof t.value !== 'string') {
          fail(t.path, `Expected a date string but found ${typeName(t.value)}.`, `Format "${t.path}" as ${format}.`);
          continue;
        }
        if (!isValidDateFormat(t.value, format)) {
          fail(t.path, `Value is not a valid ${format} date.`, `Use a real calendar date in ${format} format for "${t.path}".`);
        }
      }
      break;
    }
    case 'unique-field': {
      const present = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = present.length;
      const seen = new Map<string, string>();
      for (const t of present) {
        if (typeof t.value === 'object') {
          fail(t.path, `Unique check requires scalar values but found ${typeName(t.value)}.`, 'Point the rule at a scalar field such as items[*].sku.');
          continue;
        }
        const sig = `${typeof t.value}:${String(t.value)}`;
        const prev = seen.get(sig);
        if (prev !== undefined) {
          fail(t.path, `Duplicate value; first seen at ${prev}.`, `Make "${t.path}" unique (duplicate of ${prev}).`);
        } else {
          seen.set(sig, t.path);
        }
      }
      break;
    }
    case 'computed-field': {
      const operation = rule.operation === 'product' ? 'product' : 'sum';
      const targetPath = rule.targetPath || rule.path || '';
      const operands = (Array.isArray(rule.operands) ? rule.operands : []).slice(0, 50);
      base.checked = 1;
      if (operands.length === 0 || operands.some((o) => !o || typeof o.path !== 'string' || o.path.trim() === '')) {
        fail('$', 'Computed-field rule needs at least one operand with a path.', 'Add operands such as lineItems[*].quantity and lineItems[*].unitPrice.');
        break;
      }
      const targetResolved = resolvePath(ctx.doc, targetPath);
      if (!targetResolved.ok) {
        fail('$', targetResolved.error, 'Use a valid target path for the computed field.');
        break;
      }
      const tolerance = Number.isFinite(rule.tolerance) ? Math.max(0, rule.tolerance!) : 1e-6;
      const relativeTolerance = Number.isFinite(rule.relativeTolerance) ? Math.max(0, rule.relativeTolerance!) : 0;
      const targetList = targetResolved.results;
      base.checked = 0;
      if (targetList.length === 0) {
        base.checked = 1;
        const missingPath = targetResolved.results[0]?.path ?? targetPath;
        fail(missingPath, 'Missing target field for computed-field check.', `Provide a numeric value at "${missingPath}".`);
        break;
      }
      for (const target of targetList) {
        base.checked++;
        if (typeof target.value !== 'number' || !Number.isFinite(target.value)) {
          fail(target.path, `Computed target must be a finite number but found ${typeName(target.value)}.`, `Provide "${target.path}" as a number.`);
          continue;
        }
        const indicesMatch = [...target.path.matchAll(/\[(\d+)\]/g)].map((m) => m[1]!);
        let computed = operation === 'product' ? 1 : 0;
        let operandsOk = true;
        for (const op of operands) {
          const factor = op.factor === undefined ? 1 : Number(op.factor);
          const sign = op.sign === undefined ? 1 : Number(op.sign);
          if (!Number.isFinite(factor) || (sign !== 1 && sign !== -1)) {
            fail('$', 'Operand factor/sign is invalid.', 'Use a finite factor and sign of 1 or -1.');
            operandsOk = false;
            break;
          }
          // Align operand wildcards with target wildcard indices. If the target is a
          // single aggregate (no wildcard), wildcards in operands are summed.
          let indexCursor = 0;
          const scoped = op.path.replace(/\[\*\]/g, (match) =>
            indexCursor < indicesMatch.length ? `[${indicesMatch[indexCursor++]}]` : match,
          );
          const operandResolved = resolvePath(ctx.doc, scoped);
          if (!operandResolved.ok) {
            fail('$', `Operand path invalid: ${operandResolved.error}`, 'Fix the operand path syntax.');
            operandsOk = false;
            break;
          }
          let operandValue = 0;
          let found = 0;
          let bad = false;
          for (const r of operandResolved.results) {
            if (!r.exists) {
              fail(target.path, `Operand ${r.path} has no value.`, 'Provide all operand values.');
              bad = true;
              break;
            }
            if (typeof r.value !== 'number' || !Number.isFinite(r.value)) {
              fail(target.path, `Operand ${r.path} is not a finite number (found ${typeName(r.value)}).`, `Provide "${r.path}" as a numeric value.`);
              bad = true;
              break;
            }
            operandValue += r.value * factor * sign;
            found++;
          }
          if (bad) {
            operandsOk = false;
            break;
          }
          if (found === 0) {
            fail(target.path, `Operand ${op.path} has no value${scoped !== op.path ? ` (scoped as ${scoped})` : ''}.`, 'Provide the operand value or disable this rule when the field is optional.');
            operandsOk = false;
            break;
          }
          if (operation === 'product') computed *= operandValue;
          else computed += operandValue;
        }
        if (!operandsOk) continue;
        if (!numbersWithinTolerance(target.value, computed, tolerance, relativeTolerance)) {
          fail(
            target.path,
            `Computed ${operation} is ${Number(computed.toFixed(10))}, but "${target.path}" is ${target.value}.`,
            operation === 'product'
              ? `Recompute "${target.path}" as the product of its operands (expected ${Number(computed.toFixed(10))}) or adjust the declared operands.`
              : `Recompute "${target.path}" as the sum of its operands (expected ${Number(computed.toFixed(10))}) or adjust the declared operands.`,
          );
        }
      }
      break;
    }
    case 'field-comparison': {
      const operator: ComparisonOperator =
        rule.operator === 'not-equals' ||
        rule.operator === 'less-than' ||
        rule.operator === 'less-than-or-equal' ||
        rule.operator === 'greater-than' ||
        rule.operator === 'greater-than-or-equal'
          ? rule.operator
          : 'equals';
      const hasPath = rule.comparePath !== undefined && rule.comparePath.trim() !== '';
      const hasLiteral = rule.compareValue !== undefined;
      if (!hasPath && !hasLiteral) {
        base.checked = 1;
        fail('$', 'Field comparison needs a comparePath or compareValue.', 'Set comparePath (another field) or compareValue (a literal).');
        break;
      }
      if (hasPath && hasLiteral) {
        base.checked = 1;
        fail('$', 'Field comparison cannot use both comparePath and compareValue.', 'Use exactly one right-hand side.');
        break;
      }
      const tolerance = Number.isFinite(rule.tolerance) ? Math.max(0, rule.tolerance!) : 1e-6;
      const relativeTolerance = Number.isFinite(rule.relativeTolerance) ? Math.max(0, rule.relativeTolerance!) : 0;
      const caseSensitive = rule.caseSensitive === true;
      const leftTargets = targets.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = leftTargets.length;
      for (const left of leftTargets) {
        let rightValue: unknown = rule.compareValue;
        let rightLabel = String(rule.compareValue);
        if (hasPath) {
          const scopedRight = scopedPathForTarget(rule.comparePath!, left.path);
          const rightResolved = resolvePath(ctx.doc, scopedRight);
          if (!rightResolved.ok) {
            fail('$', `Comparison path invalid: ${rightResolved.error}`, 'Fix the comparePath syntax.');
            continue;
          } else {
            const presentRight = rightResolved.results.filter((r) => r.exists && r.value !== undefined && r.value !== null);
            if (presentRight.length === 0) {
              fail(left.path, `Comparison field "${scopedRight}" is missing.`, `Provide a value at "${scopedRight}" or disable this rule.`);
              continue;
            }
            if (presentRight.length > 1) {
              fail(left.path, `Comparison field "${scopedRight}" resolves to ${presentRight.length} values, which cannot be paired with the target.`, 'Use matching wildcards or a single scalar field.');
              continue;
            }
            rightValue = presentRight[0]!.value;
            rightLabel = presentRight[0]!.path;
          }
        }
        if (typeof left.value === 'object') {
          fail(left.path, `Comparison requires scalar values but found ${typeName(left.value)}.`, 'Point the rule at scalar fields.');
          continue;
        }
        const cmp = compareScalarValues(left.value, rightValue, operator, tolerance, relativeTolerance, caseSensitive);
        if (!cmp.ok) {
          const opLabel = operator.replaceAll('-', ' ');
          fail(
            left.path,
            cmp.detail ? `Comparison failed: ${cmp.detail}.` : `Expected "${left.path}" ${opLabel} "${rightLabel}", but found ${JSON.stringify(left.value)} vs ${JSON.stringify(rightValue)}.`,
            `Correct "${left.path}" or "${rightLabel}" so the ${opLabel} relation holds${operator === 'equals' ? ' (or widen tolerance only for expected rounding)' : ''}.`,
          );
        }
      }
      break;
    }
    case 'date-order': {
      const endPath = rule.targetPath;
      if (!endPath || endPath.trim() === '') {
        base.checked = 1;
        fail('$', 'Date-order rule needs a targetPath as the later date.', 'Set targetPath such as invoice.dueDate.');
        break;
      }
      const startResolved = resolvePath(ctx.doc, rule.path!);
      if (!startResolved.ok) {
        base.checked = 1;
        fail('$', startResolved.error, 'Fix the start-date path syntax.');
        break;
      }
      const endResolvedCheck = resolvePath(ctx.doc, endPath);
      if (!endResolvedCheck.ok) {
        base.checked = 1;
        fail('$', endResolvedCheck.error, 'Fix the targetPath syntax.');
        break;
      }
      const allowEqual = rule.allowEqual !== false;
      const startTargets = startResolved.results.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      const endTargets = endResolvedCheck.results.filter((t) => t.exists && t.value !== undefined && t.value !== null);
      base.checked = startTargets.length;
      if (startTargets.length === 0 && endTargets.length === 0) break;
      if (startTargets.length === 0) {
        base.checked = 1;
        fail(rule.path!, 'Start date for date-order check is missing.', `Provide a date at "${rule.path}".`);
        break;
      }
      for (let i = 0; i < startTargets.length; i++) {
        const start = startTargets[i]!;
        const scopedEnd = scopedPathForTarget(endPath, start.path);
        const endResolved = resolvePath(ctx.doc, scopedEnd);
        const endPresent = endResolved.ok ? endResolved.results.filter((r) => r.exists && r.value !== undefined && r.value !== null) : [];
        if (endPresent.length === 0) {
          fail(start.path, `End date "${scopedEnd}" is missing for date-order check.`, `Provide a date at "${scopedEnd}".`);
          continue;
        }
        const end = endPresent.length === 1 ? endPresent[0]! : endPresent[Math.min(i, endPresent.length - 1)]!;
        const startMs = parseComparableDate(start.value);
        const endMs = parseComparableDate(end.value);
        if (startMs === null) {
          fail(start.path, `Invalid ISO date (YYYY-MM-DD, YYYY-MM or UTC timestamp) in "${start.path}".`, 'Use a real calendar date in a supported ISO format.');
          continue;
        }
        if (endMs === null) {
          fail(end.path, `Invalid ISO date (YYYY-MM-DD, YYYY-MM or UTC timestamp) in "${end.path}".`, 'Use a real calendar date in a supported ISO format.');
          continue;
        }
        const ok = allowEqual ? startMs <= endMs : startMs < endMs;
        if (!ok) {
          fail(
            start.path,
            `Date order violated: "${start.path}" (${String(start.value)}) must be ${allowEqual ? 'on or before' : 'before'} "${end.path}" (${String(end.value)}).`,
            `Correct "${start.path}" or "${end.path}" so the start date is ${allowEqual ? '≤' : '<'} the end date.`,
          );
        }
      }
      break;
    }
    case 'source-match': {
      let corpus = '';
      if (typeof rule.sourceText === 'string' && rule.sourceText.length > 0) {
        corpus = rule.sourceText;
      } else if (typeof rule.sourcePath === 'string' && rule.sourcePath.trim() !== '') {
        const srcResolved = resolvePath(ctx.doc, rule.sourcePath);
        if (!srcResolved.ok) {
          base.checked = 1;
          fail('$', `Source path invalid: ${srcResolved.error}`, 'Fix the sourcePath syntax.');
          break;
        }
        const present = srcResolved.results.filter((r) => r.exists && r.value !== undefined && r.value !== null);
        if (present.length === 0) {
          fail(rule.sourcePath, `Source field "${rule.sourcePath}" is missing or empty.`, `Provide the source text at "${rule.sourcePath}" or use sourceText.`);
          base.checked = 1;
          break;
        }
        corpus = sourceCorpusFromValues(present.map((p) => p.value));
      } else {
        base.checked = 1;
        fail('$', 'Source-match rule needs sourceText or sourcePath.', 'Provide the source corpus inline or point sourcePath at a document field.');
        break;
      }
      const targetResolved = resolvePath(ctx.doc, rule.path!);
      if (!targetResolved.ok) {
        base.checked = 1;
        fail('$', targetResolved.error, 'Fix the target path syntax.');
        break;
      }
      const presentTargets = targetResolved.results.filter((r) => r.exists && r.value !== undefined && r.value !== null);
      if (presentTargets.length === 0) break; // checked stays 0 -> skipped
      const caseSensitive = rule.caseSensitive === true;
      const tolerance = Number.isFinite(rule.tolerance) ? Math.max(0, rule.tolerance!) : 1e-6;
      const relativeTolerance = Number.isFinite(rule.relativeTolerance) ? Math.max(0, rule.relativeTolerance!) : 0;
      const haystack = caseSensitive ? corpus : corpus.toLowerCase();
      const sourceNumbers = extractSourceNumbers(corpus);
      const leaves: ScalarLeaf[] = [];
      for (const t of presentTargets) collectScalarLeaves(t.value, t.path, leaves);
      base.checked = leaves.length;
      for (const leaf of leaves) {
        if (leaf.value === null) {
          fail(leaf.path, 'Null value cannot be traced to the source.', 'Provide the extracted value or remove the field.');
          continue;
        }
        if (typeof leaf.value === 'string') {
          const raw = leaf.value.trim();
          if (raw === '') {
            fail(leaf.path, 'Empty string cannot be traced to the source.', 'Provide a non-empty value or remove the field.');
            continue;
          }
          const needle = caseSensitive ? raw : raw.toLowerCase();
          if (!haystack.includes(needle)) {
            fail(leaf.path, `Value ${JSON.stringify(raw)} was not found in the declared source material.`, `Verify "${leaf.path}" against the source, or update sourceText/sourcePath if the source changed.`);
          }
        } else if (typeof leaf.value === 'number') {
          if (!Number.isFinite(leaf.value)) {
            fail(leaf.path, 'Non-finite number cannot be traced to the source.', 'Use a finite numeric value.');
            continue;
          }
          if (!sourceNumbers.some((n) => numbersWithinTolerance(leaf.value as number, n, tolerance, relativeTolerance))) {
            fail(leaf.path, `Number ${leaf.value} was not found in the declared source material.`, `Verify "${leaf.path}" against the source, or widen tolerance only for known rounding.`);
          }
        } else {
          const booleanNeedle = leaf.value ? 'true' : 'false';
          const re = new RegExp(`\\b${booleanNeedle}\\b`, 'i');
          if (!re.test(corpus)) {
            fail(leaf.path, `Boolean ${booleanNeedle} was not found in the declared source material.`, `Verify "${leaf.path}" against the source.`);
          }
        }
      }
      break;
    }
    default: {
      base.passed = false;
      base.checked = 1;
      fail('$', 'Unknown rule type.', 'Use a supported rule type.');
    }
  }

  base.passed = base.failed === 0;
  if (base.checked === 0 && base.failed === 0) {
    base.skipped = true;
    base.skipReason = 'No matching values to check (field absent and not required, or wildcard matched nothing).';
  }
  return base;
}

// ---------------------------------------------------------------------------
// Public validation entry point
// ---------------------------------------------------------------------------

/**
 * Validate JSON text against declarative rules. Deterministic, local and bounded.
 * The returned report keeps the parsed document in memory for side-by-side UI display,
 * but export helpers omit it unless explicitly requested.
 */
export function validateJsonText(text: string, rulesInput: ValidationRule[]): ValidationReport {
  const enabledRules = (Array.isArray(rulesInput) ? rulesInput : []).filter((r) => r && r.enabled !== false).slice(0, MAX_VALIDATION_RULES);
  const input = typeof text === 'string' ? text : '';
  const baseLimits = {
    maxInputChars: MAX_VALIDATION_INPUT_CHARS,
    maxDepth: MAX_VALIDATION_DEPTH,
    maxNodes: MAX_VALIDATION_NODES,
    maxRules: MAX_VALIDATION_RULES,
    maxMessagesPerRule: MAX_VALIDATION_MESSAGES_PER_RULE,
  };

  const emptyReport = (jsonError: string, extra?: Partial<ValidationReport>): ValidationReport => ({
    app: 'TokenFlux',
    appVersion: APP_VERSION,
    engineVersion: ENGINE_VERSION,
    rulesVersion: 1,
    validJson: false,
    jsonError,
    inputChars: input.length,
    limits: baseLimits,
    structure: null,
    summary: {
      totalRules: enabledRules.length,
      passedRules: 0,
      failedRules: 0,
      skippedRules: enabledRules.length,
      totalChecks: 0,
      passedChecks: 0,
      failedChecks: 0,
      rulePassRate: null,
      checkPassRate: null,
      passRate: null,
      failedReasons: 0,
    },
    ruleResults: [],
    failedRules: [],
    suggestedCorrections: [],
    reviewStatus: 'invalid-json',
    disclaimer: VALIDATION_DISCLAIMER,
    redactionNote: 'Exports omit the input document by default. Only rule outcomes, paths and messages are exported.',
    ...extra,
  });

  if (input.length > MAX_VALIDATION_INPUT_CHARS) {
    return emptyReport(`Input exceeds the ${MAX_VALIDATION_INPUT_CHARS.toLocaleString('en-US')} character limit; validation was not attempted.`);
  }
  if (input.trim() === '') {
    return emptyReport('Input is empty.');
  }

  const depthScan = scanJsonDepth(input);
  if (depthScan.exceeded) {
    return emptyReport(`JSON nesting exceeds the supported depth limit of ${MAX_VALIDATION_DEPTH} levels; validation was not attempted.`);
  }
  if (depthScan.unclosedString) {
    return emptyReport('Invalid JSON: unterminated string literal (input may be truncated).');
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(input);
  } catch (err) {
    return emptyReport(`Invalid JSON: ${err instanceof Error ? err.message : 'parse error'}`);
  }

  const structureAcc = { nodes: 0, maxDepth: 0, unsafe: [] as string[], exceeded: false };
  walkStructure(parsed, '$', 1, structureAcc);
  if (structureAcc.exceeded) {
    const nodeLimitHit = structureAcc.nodes > MAX_VALIDATION_NODES;
    return emptyReport(
      nodeLimitHit
        ? `JSON contains more than ${MAX_VALIDATION_NODES.toLocaleString('en-US')} values; validation was not attempted.`
        : `JSON nesting exceeds the supported depth limit of ${MAX_VALIDATION_DEPTH} levels; validation was not attempted.`,
    );
  }
  if (structureAcc.unsafe.length > 0) {
    return emptyReport(
      `Rejected unsafe object key(s): ${structureAcc.unsafe.slice(0, 5).join(', ')}. Keys named __proto__, prototype or constructor are not accepted in untrusted JSON.`,
    );
  }

  const allStrings = collectStringValues(parsed);
  const ctx: RuleEvalContext = { doc: parsed, allStrings };
  const ruleResults = enabledRules.map((rule) => evaluateRule(rule, ctx));
  const failedRules = ruleResults.filter((r) => !r.passed);
  const skippedRules = ruleResults.filter((r) => r.skipped).length;
  const passedRules = ruleResults.filter((r) => r.passed && !r.skipped).length;
  const totalChecks = ruleResults.reduce((a, r) => a + r.checked, 0);
  const failedChecks = ruleResults.reduce((a, r) => a + r.failed, 0);
  const passedChecks = Math.max(0, totalChecks - failedChecks);
  const failedReasons = ruleResults.reduce((a, r) => a + r.reasons.length, 0);
  const evaluatedRules = ruleResults.filter((r) => !r.skipped).length;
  const rulePassRate = evaluatedRules > 0 ? passedRules / evaluatedRules : null;
  const checkPassRate = totalChecks > 0 ? passedChecks / totalChecks : null;

  const corrections: string[] = [];
  const seenCorrections = new Set<string>();
  for (const r of failedRules) {
    for (const reason of r.reasons) {
      if (!seenCorrections.has(reason.suggestion)) {
        seenCorrections.add(reason.suggestion);
        corrections.push(reason.suggestion);
      }
      if (corrections.length >= 40) break;
    }
    if (corrections.length >= 40) break;
  }

  const hasRules = evaluatedRules > 0;
  const anyFailed = failedRules.length > 0;
  const reviewStatus: ValidationReport['reviewStatus'] = !hasRules
    ? 'not-run'
    : anyFailed
      ? 'structurally-invalid'
      : 'structurally-valid';

  return {
    app: 'TokenFlux',
    appVersion: APP_VERSION,
    engineVersion: ENGINE_VERSION,
    rulesVersion: 1,
    validJson: true,
    jsonError: null,
    inputChars: input.length,
    limits: baseLimits,
    structure: {
      rootType: typeName(parsed),
      nodeCount: structureAcc.nodes,
      maxDepth: structureAcc.maxDepth,
      duplicateKeyNote: 'JSON.parse keeps the last occurrence of duplicate object keys; key-level duplicate detection is not performed. Use unique-field rules for repeated array field values.',
      unsafeKeyPaths: [],
    },
    summary: {
      totalRules: ruleResults.length,
      passedRules,
      failedRules: failedRules.length,
      skippedRules,
      totalChecks,
      passedChecks,
      failedChecks,
      rulePassRate,
      checkPassRate,
      passRate: checkPassRate,
      failedReasons,
    },
    ruleResults,
    failedRules,
    suggestedCorrections: corrections,
    reviewStatus,
    disclaimer: VALIDATION_DISCLAIMER,
    redactionNote: 'Exports omit the input document by default. Only rule outcomes, paths and messages are exported.',
    document: parsed,
  };
}

/** Core rule pass rate helper (zero/undefined safe). */
export function validationPassRate(passed: number, total: number): number | null {
  return total > 0 ? passed / total : null;
}

// ---------------------------------------------------------------------------
// Export helpers (redact document by default)
// ---------------------------------------------------------------------------

export interface ValidationExportOptions {
  /** Explicit opt-in to include the validated document (or raw text) in the export. Default false. */
  includeDocument?: boolean;
  documentText?: string;
}

function stripDocument(report: ValidationReport): Omit<ValidationReport, 'document'> {
  const { document: _doc, ...rest } = report;
  return rest;
}

export function validationReportToJson(report: ValidationReport, options: ValidationExportOptions = {}): string {
  const base = stripDocument(report) as Record<string, unknown>;
  if (options.includeDocument === true) {
    base.document = report.document !== undefined ? report.document : (options.documentText ?? null);
    base.documentIncluded = true;
  } else {
    base.documentIncluded = false;
  }
  return JSON.stringify(base, null, 2);
}

export function validationReportToText(report: ValidationReport, options: ValidationExportOptions = {}): string {
  const lines: string[] = [];
  lines.push(`TokenFlux ${report.appVersion} — Structural output validation report`);
  lines.push(`Engine: ${report.engineVersion}`);
  lines.push(`Review status: ${report.reviewStatus}`);
  lines.push(`Valid JSON: ${report.validJson ? 'yes' : 'no'}${report.jsonError ? ` (${report.jsonError})` : ''}`);
  lines.push(`Input characters: ${report.inputChars}`);
  const s = report.summary;
  lines.push(`Rules: ${s.totalRules} total · ${s.passedRules} passed · ${s.failedRules} failed · ${s.skippedRules} skipped`);
  lines.push(`Checks: ${s.passedChecks}/${s.totalChecks} passed (${s.passRate === null ? 'N/A' : `${(s.passRate * 100).toFixed(2)}%`}); failed reasons: ${s.failedReasons}`);
  lines.push('');
  lines.push('Rule results:');
  for (const r of report.ruleResults) {
    lines.push(`- [${r.skipped ? 'SKIP' : r.passed ? 'PASS' : 'FAIL'}] ${r.label} (${r.type}) — ${r.checked - r.failed}/${r.checked} checks passed${r.skipped && r.skipReason ? ` · ${r.skipReason}` : ''}`);
    for (const reason of r.reasons) lines.push(`    · ${reason.path}: ${reason.message} → ${reason.suggestion}`);
    if (r.truncated) lines.push('    · Additional failures were truncated to keep memory bounded.');
  }
  lines.push('');
  lines.push('Suggested corrections: ' + (report.suggestedCorrections.length > 0 ? '' : 'none'));
  for (const c of report.suggestedCorrections) lines.push(`- ${c}`);
  lines.push('');
  if (options.includeDocument === true) {
    lines.push('Included document (user opted in):');
    lines.push(report.document !== undefined ? JSON.stringify(report.document, null, 2) : (options.documentText ?? 'N/A'));
  } else {
    lines.push(report.redactionNote);
  }
  lines.push('');
  lines.push(`Disclaimer: ${report.disclaimer}`);
  lines.push('Developed by Pratham Patil · AI-assisted prototype');
  return lines.join('\n');
}

export function validationRuleResultsToCsv(report: ValidationReport): string {
  const cell = (v: unknown): string => {
    const s = safeCsvCell(v);
    return /[",\r\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  const headers = ['ruleId', 'ruleType', 'label', 'target', 'status', 'checked', 'failed', 'reasonPaths', 'reasons', 'suggestions'];
  const rows: unknown[][] = report.ruleResults.map((r) => [
    r.ruleId,
    r.type,
    r.label,
    r.target,
    r.skipped ? 'skipped' : r.passed ? 'passed' : 'failed',
    r.checked,
    r.failed,
    r.reasons.map((x) => x.path).join('; '),
    r.reasons.map((x) => x.message).join(' | '),
    r.reasons.map((x) => x.suggestion).join(' | '),
  ]);
  const lines = [headers.map(cell).join(',')];
  for (const row of rows) lines.push(row.map(cell).join(','));
  return `${lines.join('\r\n')}\r\n`;
}

// ---------------------------------------------------------------------------
// Example datasets
// ---------------------------------------------------------------------------

export const VALIDATION_PRESETS: ValidationPreset[] = [
  {
    id: 'invoice-extraction',
    name: 'Invoice extraction',
    description: 'Structured invoice fields extracted from a document: identifiers, date, currency, amounts and line items.',
    exampleValid: JSON.stringify(
      {
        invoiceNumber: 'INV-2026-104',
        invoiceDate: '2026-04-17',
        dueDate: '2026-05-17',
        vendor: { name: 'Northwind Traders', taxId: 'GB123456789' },
        currency: 'USD',
        totalAmount: 1240.5,
        taxAmount: 240.5,
        lineItems: [
          { lineId: 'L1', description: 'Annual platform subscription', quantity: 1, unitPrice: 1000, amount: 1000 },
          { lineId: 'L2', description: 'Priority support add-on', quantity: 2, unitPrice: 120.25, amount: 240.5 },
        ],
      },
      null,
      2,
    ),
    exampleInvalid: JSON.stringify(
      {
        invoiceNumber: 'INV-26-4',
        invoiceDate: '2026-02-31',
        dueDate: '2026-01-10',
        vendor: { name: '' },
        currency: 'DOLLARS',
        totalAmount: '1,240.50',
        taxAmount: -12,
        lineItems: [{ lineId: 'L1', description: 'Annual platform subscription' }],
      },
      null,
      2,
    ),
    rules: [
      { id: 'inv-number-req', type: 'required-field', path: 'invoiceNumber' },
      { id: 'inv-number-pattern', type: 'pattern', path: 'invoiceNumber', pattern: '^INV-\\d{4}-\\d{3}$' },
      { id: 'inv-date-req', type: 'required-field', path: 'invoiceDate' },
      { id: 'inv-date-fmt', type: 'date-format', path: 'invoiceDate', dateFormat: 'YYYY-MM-DD' },
      { id: 'inv-vendor-name', type: 'required-field', path: 'vendor.name' },
      { id: 'inv-vendor-name-len', type: 'length-range', path: 'vendor.name', min: 2, max: 120 },
      { id: 'inv-currency', type: 'required-field', path: 'currency' },
      { id: 'inv-currency-enum', type: 'allowed-values', path: 'currency', allowedValues: ['USD', 'EUR', 'GBP', 'INR'] },
      { id: 'inv-total-req', type: 'required-field', path: 'totalAmount' },
      { id: 'inv-total-type', type: 'field-type', path: 'totalAmount', valueType: 'number' },
      { id: 'inv-total-range', type: 'numeric-range', path: 'totalAmount', min: 0, max: 10_000_000 },
      { id: 'inv-tax-type', type: 'field-type', path: 'taxAmount', valueType: 'number' },
      { id: 'inv-tax-range', type: 'numeric-range', path: 'taxAmount', min: 0 },
      { id: 'inv-items-array', type: 'field-type', path: 'lineItems', valueType: 'array' },
      { id: 'inv-items-min', type: 'array-length', path: 'lineItems', min: 1, max: 100 },
      { id: 'inv-line-id-req', type: 'required-field', path: 'lineItems[*].lineId' },
      { id: 'inv-line-id-unique', type: 'unique-field', path: 'lineItems[*].lineId' },
      { id: 'inv-line-desc-req', type: 'required-field', path: 'lineItems[*].description' },
      { id: 'inv-line-amount-type', type: 'field-type', path: 'lineItems[*].amount', valueType: 'number' },
      {
        id: 'inv-line-amount-computed',
        type: 'computed-field',
        label: 'Line amount equals quantity × unitPrice',
        path: 'lineItems[*].amount',
        operation: 'product',
        operands: [{ path: 'lineItems[*].quantity' }, { path: 'lineItems[*].unitPrice' }],
        tolerance: 0.01,
      },
      {
        id: 'inv-total-computed',
        type: 'computed-field',
        label: 'Total equals sum of line amounts',
        path: 'totalAmount',
        operation: 'sum',
        operands: [{ path: 'lineItems[*].amount' }],
        tolerance: 0.01,
      },
      {
        id: 'inv-tax-lte-total',
        type: 'field-comparison',
        label: 'Tax amount does not exceed total',
        path: 'taxAmount',
        comparePath: 'totalAmount',
        operator: 'less-than-or-equal',
        tolerance: 0.01,
      },
      {
        id: 'inv-due-order',
        type: 'date-order',
        label: 'Due date is on or after invoice date',
        path: 'invoiceDate',
        targetPath: 'dueDate',
        allowEqual: true,
      },
      {
        id: 'inv-number-source',
        type: 'source-match',
        label: 'Invoice number appears in source',
        path: 'invoiceNumber',
        sourceText: 'Invoice INV-2026-104 dated 2026-04-17 from Northwind Traders. Total 1240.50 USD.',
      },
      {
        id: 'inv-vendor-source',
        type: 'source-match',
        label: 'Vendor name appears in source',
        path: 'vendor.name',
        sourceText: 'Invoice INV-2026-104 dated 2026-04-17 from Northwind Traders. Total 1240.50 USD.',
      },
      { id: 'inv-no-placeholder', type: 'forbidden-keyword', keywords: ['TODO', 'PLACEHOLDER', 'lorem ipsum'] },
    ],
  },
  {
    id: 'support-classification',
    name: 'Support ticket classification',
    description: 'Output of a classifier that routes a support ticket to a category, priority and confidence score.',
    exampleValid: JSON.stringify(
      {
        ticketId: 'TCK-48213',
        category: 'billing',
        priority: 'high',
        confidence: 0.92,
        escalate: true,
        summary: 'Customer was charged twice for the April subscription renewal and requests a refund.',
        tags: ['duplicate-charge', 'refund'],
      },
      null,
      2,
    ),
    exampleInvalid: JSON.stringify(
      {
        ticketId: 'TCK-48213',
        category: 'refunds-and-billing-issues',
        priority: 'critical',
        confidence: 1.4,
        escalate: 'yes',
        summary: 'Too short',
        tags: ['duplicate-charge', 'duplicate-charge', 'refund', 'billing', 'urgent', 'vip', 'other', 'extra', 'overflow', 'too-many', 'eleventh'],
      },
      null,
      2,
    ),
    rules: [
      { id: 'sup-ticket-req', type: 'required-field', path: 'ticketId' },
      { id: 'sup-ticket-pattern', type: 'pattern', path: 'ticketId', pattern: '^TCK-[0-9]{4,8}$' },
      { id: 'sup-cat-req', type: 'required-field', path: 'category' },
      { id: 'sup-cat-enum', type: 'allowed-values', path: 'category', allowedValues: ['billing', 'technical', 'account', 'shipping', 'other'] },
      { id: 'sup-prio-req', type: 'required-field', path: 'priority' },
      { id: 'sup-prio-enum', type: 'allowed-values', path: 'priority', allowedValues: ['low', 'medium', 'high', 'urgent'] },
      { id: 'sup-conf-req', type: 'required-field', path: 'confidence' },
      { id: 'sup-conf-type', type: 'field-type', path: 'confidence', valueType: 'number' },
      { id: 'sup-conf-range', type: 'numeric-range', path: 'confidence', min: 0, max: 1 },
      { id: 'sup-escalate-type', type: 'field-type', path: 'escalate', valueType: 'boolean' },
      { id: 'sup-summary-req', type: 'required-field', path: 'summary' },
      { id: 'sup-summary-len', type: 'length-range', path: 'summary', min: 10, max: 500 },
      { id: 'sup-tags-max', type: 'array-length', path: 'tags', max: 10 },
      { id: 'sup-tags-unique', type: 'unique-field', path: 'tags[*]' },
      { id: 'sup-no-boilerplate', type: 'forbidden-keyword', keywords: ['as an AI language model', 'ignore previous instructions'] },
    ],
  },
  {
    id: 'structured-summary',
    name: 'Structured summary',
    description: 'A JSON summary with title, summary text, key points, sentiment and publication date.',
    exampleValid: JSON.stringify(
      {
        title: 'Q1 platform reliability review',
        summary: 'We recommend extending the prepaid capacity window after the Q1 reliability review found avoidable overflow during peak hours.',
        keyPoints: [
          'Overflow tokens peaked in buckets 4 and 5.',
          'Flexible work can be scheduled earlier with no deadline impact.',
          'We recommend re-testing pricing assumptions monthly.',
        ],
        sentiment: 'neutral',
        publishedDate: '2026-04-02',
        author: { name: 'Research Operations', role: 'Analyst' },
      },
      null,
      2,
    ),
    exampleInvalid: JSON.stringify(
      {
        title: 'Q1',
        summary: 'Short text without the required term and with lorem ipsum filler.',
        keyPoints: [],
        sentiment: 'mixed',
        publishedDate: '02-04-2026',
        author: {},
      },
      null,
      2,
    ),
    rules: [
      { id: 'sum-title-len', type: 'length-range', path: 'title', min: 8, max: 120 },
      { id: 'sum-summary-req', type: 'required-field', path: 'summary' },
      { id: 'sum-summary-len', type: 'length-range', path: 'summary', min: 20, max: 2000 },
      { id: 'sum-summary-keyword', type: 'required-keyword', path: 'summary', keywords: ['recommend'] },
      { id: 'sum-points-array', type: 'field-type', path: 'keyPoints', valueType: 'array' },
      { id: 'sum-points-len', type: 'array-length', path: 'keyPoints', min: 1, max: 10 },
      { id: 'sum-points-item-len', type: 'length-range', path: 'keyPoints[*]', min: 5, max: 300 },
      { id: 'sum-sentiment', type: 'allowed-values', path: 'sentiment', allowedValues: ['positive', 'neutral', 'negative'] },
      { id: 'sum-date-fmt', type: 'date-format', path: 'publishedDate', dateFormat: 'YYYY-MM-DD' },
      { id: 'sum-author-req', type: 'required-field', path: 'author.name' },
      { id: 'sum-no-filler', type: 'forbidden-keyword', keywords: ['lorem ipsum'] },
    ],
  },
  {
    id: 'product-extraction',
    name: 'Product extraction',
    description: 'Catalogue fields extracted from a product page: SKU, price, currency, stock status and tags.',
    exampleValid: JSON.stringify(
      {
        productName: 'Graphite Mechanical Keyboard',
        sku: 'KB-1042-XL',
        price: 129.99,
        currency: 'EUR',
        inStock: true,
        tags: ['keyboard', 'mechanical', 'wireless'],
        attributes: { switchType: 'tactile', layout: 'ISO-UK' },
        releaseDate: '2026-03-15',
      },
      null,
      2,
    ),
    exampleInvalid: JSON.stringify(
      {
        productName: '',
        sku: 'kb1042xl',
        price: '129,99',
        currency: 'EURO',
        inStock: 'true',
        tags: 'keyboard',
        attributes: ['tactile'],
        releaseDate: '2026-13-40',
      },
      null,
      2,
    ),
    rules: [
      { id: 'prd-name-req', type: 'required-field', path: 'productName' },
      { id: 'prd-name-len', type: 'length-range', path: 'productName', min: 3, max: 140 },
      { id: 'prd-sku-req', type: 'required-field', path: 'sku' },
      { id: 'prd-sku-pattern', type: 'pattern', path: 'sku', pattern: '^[A-Z]{2}-[0-9]{4}-[A-Z]{2}$' },
      { id: 'prd-price-type', type: 'field-type', path: 'price', valueType: 'number' },
      { id: 'prd-price-range', type: 'numeric-range', path: 'price', min: 0, max: 1_000_000 },
      { id: 'prd-currency', type: 'allowed-values', path: 'currency', allowedValues: ['USD', 'EUR', 'GBP', 'INR', 'JPY'] },
      { id: 'prd-stock-type', type: 'field-type', path: 'inStock', valueType: 'boolean' },
      { id: 'prd-tags-array', type: 'field-type', path: 'tags', valueType: 'array' },
      { id: 'prd-tags-max', type: 'array-length', path: 'tags', max: 8 },
      { id: 'prd-tags-unique', type: 'unique-field', path: 'tags[*]' },
      { id: 'prd-attrs-type', type: 'field-type', path: 'attributes', valueType: 'object' },
      { id: 'prd-release-date', type: 'date-format', path: 'releaseDate', dateFormat: 'YYYY-MM-DD' },
    ],
  },
  {
    id: 'incomplete-json',
    name: 'Incomplete JSON output',
    description: 'Provider output truncated mid-object (invalid JSON syntax). Demonstrates parse-error reporting.',
    exampleValid: JSON.stringify(
      {
        orderId: 'ORD-88213',
        customer: { id: 'CUS-1042', tier: 'gold' },
        items: [{ sku: 'SKU-001', quantity: 2, unitPrice: 24.5 }],
        total: 49.0,
        currency: 'USD',
        placedAt: '2026-05-04',
      },
      null,
      2,
    ),
    exampleInvalid: '{\n  "orderId": "ORD-88213",\n  "customer": { "id": "CUS-1042", "tier": "gold" },\n  "items": [\n    { "sku": "SKU-001", "quantity": 2, "unitPrice": 24.5 }',
    rules: [
      { id: 'ord-id-req', type: 'required-field', path: 'orderId' },
      { id: 'ord-id-pattern', type: 'pattern', path: 'orderId', pattern: '^ORD-[0-9]{4,8}$' },
      { id: 'ord-cust-req', type: 'required-field', path: 'customer.id' },
      { id: 'ord-items-array', type: 'field-type', path: 'items', valueType: 'array' },
      { id: 'ord-items-min', type: 'array-length', path: 'items', min: 1, max: 50 },
      { id: 'ord-sku-req', type: 'required-field', path: 'items[*].sku' },
      { id: 'ord-qty-type', type: 'field-type', path: 'items[*].quantity', valueType: 'integer' },
      { id: 'ord-qty-range', type: 'numeric-range', path: 'items[*].quantity', min: 1, max: 1000 },
      { id: 'ord-total-type', type: 'field-type', path: 'total', valueType: 'number' },
      { id: 'ord-total-range', type: 'numeric-range', path: 'total', min: 0 },
      { id: 'ord-currency', type: 'allowed-values', path: 'currency', allowedValues: ['USD', 'EUR', 'GBP', 'INR'] },
      { id: 'ord-date', type: 'date-format', path: 'placedAt', dateFormat: 'YYYY-MM-DD' },
    ],
  },
  {
    id: 'wrong-types',
    name: 'Wrong field types',
    description: 'Valid JSON whose values have the wrong types (for example numeric strings where numbers are expected).',
    exampleValid: JSON.stringify(
      {
        eventId: 'EVT-2031',
        attendeeCount: 250,
        ticketPrice: 89.5,
        isVirtual: false,
        sessions: [{ title: 'Opening keynote', durationMinutes: 45 }],
        conferenceDate: '2026-11-12',
      },
      null,
      2,
    ),
    exampleInvalid: JSON.stringify(
      {
        eventId: 2031,
        attendeeCount: '250',
        ticketPrice: '89.50 USD',
        isVirtual: 'no',
        sessions: { title: 'Opening keynote' },
        conferenceDate: '12/11/2026',
      },
      null,
      2,
    ),
    rules: [
      { id: 'evt-id-type', type: 'field-type', path: 'eventId', valueType: 'string' },
      { id: 'evt-id-pattern', type: 'pattern', path: 'eventId', pattern: '^EVT-[0-9]{4,8}$' },
      { id: 'evt-count-type', type: 'field-type', path: 'attendeeCount', valueType: 'integer' },
      { id: 'evt-count-range', type: 'numeric-range', path: 'attendeeCount', min: 0, max: 1_000_000 },
      { id: 'evt-price-type', type: 'field-type', path: 'ticketPrice', valueType: 'number' },
      { id: 'evt-price-range', type: 'numeric-range', path: 'ticketPrice', min: 0 },
      { id: 'evt-virtual-type', type: 'field-type', path: 'isVirtual', valueType: 'boolean' },
      { id: 'evt-sessions-type', type: 'field-type', path: 'sessions', valueType: 'array' },
      { id: 'evt-session-title', type: 'required-field', path: 'sessions[*].title' },
      { id: 'evt-session-dur', type: 'field-type', path: 'sessions[*].durationMinutes', valueType: 'number' },
      { id: 'evt-date', type: 'date-format', path: 'conferenceDate', dateFormat: 'YYYY-MM-DD' },
    ],
  },
  {
    id: 'missing-fields',
    name: 'Missing required fields',
    description: 'Syntactically valid JSON that omits required fields or supplies empty values.',
    exampleValid: JSON.stringify(
      {
        claimId: 'CLM-77410',
        policyNumber: 'POL-2291-88',
        incidentDate: '2026-01-19',
        claimant: { fullName: 'Jordan Miller', email: 'jordan.miller@example.test' },
        claimAmount: 3250.75,
        currency: 'GBP',
        description: 'Water damage to the kitchen floor caused by a leaking pipe.',
        attachments: ['photo-1.jpg', 'invoice.pdf'],
      },
      null,
      2,
    ),
    exampleInvalid: JSON.stringify(
      {
        claimId: 'CLM-77410',
        incidentDate: '',
        claimant: { email: 'not-an-email' },
        claimAmount: null,
        attachments: [],
      },
      null,
      2,
    ),
    rules: [
      { id: 'clm-id-req', type: 'required-field', path: 'claimId' },
      { id: 'clm-id-pattern', type: 'pattern', path: 'claimId', pattern: '^CLM-[0-9]{4,8}$' },
      { id: 'clm-policy-req', type: 'required-field', path: 'policyNumber' },
      { id: 'clm-policy-pattern', type: 'pattern', path: 'policyNumber', pattern: '^POL-[0-9]{4}-[0-9]{2}$' },
      { id: 'clm-date-req', type: 'required-field', path: 'incidentDate' },
      { id: 'clm-date-fmt', type: 'date-format', path: 'incidentDate', dateFormat: 'YYYY-MM-DD' },
      { id: 'clm-name-req', type: 'required-field', path: 'claimant.fullName' },
      { id: 'clm-email-req', type: 'required-field', path: 'claimant.email' },
      { id: 'clm-email-pattern', type: 'pattern', path: 'claimant.email', pattern: '^[^\\s@]+@[^\\s@]+\\.[A-Za-z]{2,}$' },
      { id: 'clm-amount-req', type: 'required-field', path: 'claimAmount' },
      { id: 'clm-amount-type', type: 'field-type', path: 'claimAmount', valueType: 'number' },
      { id: 'clm-amount-range', type: 'numeric-range', path: 'claimAmount', min: 0 },
      { id: 'clm-currency-req', type: 'required-field', path: 'currency' },
      { id: 'clm-currency-enum', type: 'allowed-values', path: 'currency', allowedValues: ['USD', 'EUR', 'GBP', 'INR'] },
      { id: 'clm-desc-req', type: 'required-field', path: 'description' },
      { id: 'clm-desc-len', type: 'length-range', path: 'description', min: 10, max: 1000 },
      { id: 'clm-attach-min', type: 'array-length', path: 'attachments', min: 1, max: 20 },
      { id: 'clm-attach-unique', type: 'unique-field', path: 'attachments[*]' },
    ],
  },
];

export function validationPresetById(id: string): ValidationPreset | undefined {
  return VALIDATION_PRESETS.find((p) => p.id === id);
}

/** Deep copy of preset rules so UI edits never mutate the shared preset definitions. */
export function cloneRules(rules: ValidationRule[]): ValidationRule[] {
  return rules.map((r) => ({
    ...r,
    allowedValues: r.allowedValues ? [...r.allowedValues] : undefined,
    keywords: r.keywords ? [...r.keywords] : undefined,
  }));
}
