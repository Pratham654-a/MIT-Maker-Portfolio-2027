/**
 * Deterministic prompt optimisation engine.
 *
 * Important honesty notes:
 *  - This engine performs *structural* text transformations only. It never rewrites
 *    tokens, never paraphrases and never calls a model. It cannot establish semantic
 *    equivalence; structural preservation checks are necessary but not sufficient.
 *  - Potentially destructive operations (sentence dedupe, boilerplate removal, etc.)
 *    are individually toggleable and always reversible because the original text is
 *    never overwritten and the transformations are pure functions of (text, options).
 */

export type OptimisationMode = 'conservative' | 'balanced' | 'aggressive';

export interface OptimisationOptions {
  mode: OptimisationMode;
  trimTrailingWhitespace: boolean;
  collapseSpaces: boolean;
  collapseBlankLines: boolean;
  removeDuplicateParagraphs: boolean;
  removeDuplicateLines: boolean;
  removeDuplicateSentences: boolean;
  removeBoilerplate: boolean;
  /** Extra user-supplied boilerplate sentence prefixes (case-insensitive). */
  customBoilerplatePhrases: string[];
}

export type ChangeType =
  | 'duplicate-paragraph'
  | 'duplicate-line'
  | 'duplicate-sentence'
  | 'boilerplate';

export interface OptimisationChange {
  id: string;
  type: ChangeType;
  line: number;
  removed: string;
  reason: string;
}

export interface DiffLine {
  type: 'same' | 'removed' | 'added';
  text: string;
  oldLine?: number;
  newLine?: number;
}

export interface StructuralCheck {
  id: string;
  name: string;
  passed: boolean;
  detail: string;
}

export interface OptimisationResult {
  mode: OptimisationMode;
  options: OptimisationOptions;
  originalText: string;
  optimisedText: string;
  originalLineCount: number;
  optimisedLineCount: number;
  changes: OptimisationChange[];
  changesTruncated: boolean;
  whitespaceEdits: number;
  skippedOperations: string[];
  diff: DiffLine[];
  checks: StructuralCheck[];
  allChecksPassed: boolean;
  semanticEquivalenceEstablished: false;
  notes: string[];
}

export const MODE_DESCRIPTIONS: Record<OptimisationMode, string> = {
  conservative: 'Only trims trailing whitespace outside protected blocks, collapses long blank-line runs and removes exact duplicate paragraphs/long lines. Code, JSON, tables, quotes, numbers and URLs are left untouched.',
  balanced: 'Adds duplicate sentence removal and in-line space collapsing outside protected blocks. Duplicate content that contains numeric constraints, URLs or code is left untouched.',
  aggressive: 'Adds optional boilerplate sentence removal and deduplicates shorter repeated units. Review the diff carefully: this mode is opt-in and may remove content you wanted to keep.',
};

export function defaultOptionsForMode(mode: OptimisationMode): OptimisationOptions {
  switch (mode) {
    case 'conservative':
      return {
        mode,
        trimTrailingWhitespace: true,
        collapseSpaces: false,
        collapseBlankLines: true,
        removeDuplicateParagraphs: true,
        removeDuplicateLines: true,
        removeDuplicateSentences: false,
        removeBoilerplate: false,
        customBoilerplatePhrases: [],
      };
    case 'balanced':
      return {
        mode,
        trimTrailingWhitespace: true,
        collapseSpaces: true,
        collapseBlankLines: true,
        removeDuplicateParagraphs: true,
        removeDuplicateLines: true,
        removeDuplicateSentences: true,
        removeBoilerplate: false,
        customBoilerplatePhrases: [],
      };
    case 'aggressive':
      return {
        mode,
        trimTrailingWhitespace: true,
        collapseSpaces: true,
        collapseBlankLines: true,
        removeDuplicateParagraphs: true,
        removeDuplicateLines: true,
        removeDuplicateSentences: true,
        removeBoilerplate: true,
        customBoilerplatePhrases: [],
      };
  }
}

/** Thresholds per mode. */
const THRESHOLDS = {
  conservative: { maxBlankLines: 2, paragraphMin: 60, lineMin: 28, sentenceMin: 30, aggressiveUnits: false },
  balanced: { maxBlankLines: 1, paragraphMin: 30, lineMin: 14, sentenceMin: 24, aggressiveUnits: false },
  aggressive: { maxBlankLines: 1, paragraphMin: 16, lineMin: 7, sentenceMin: 14, aggressiveUnits: true },
} as const;

export const BUILTIN_BOILERPLATE_PHRASES: string[] = [
  'as an ai language model',
  'it is important to note that',
  'please note that',
  "in today's fast-paced world",
  'in today’s fast-paced world',
  'i hope this helps',
  'hope this helps',
  'let me know if you have any questions',
  'let me know if you need anything else',
  'of course!',
  'certainly!',
  'sure thing!',
  "please don't hesitate to reach out",
  'thank you for your understanding',
];

const NEGATION_RE =
  /\b(?:not|no|never|none|neither|nor|cannot|can't|cant|won't|dont|don't|do not|does not|must not|should not|mustn't|avoid|without|except|unless|prohibit(?:ed)?|forbid(?:den)?)\b/i;

const URL_RE = /https?:\/\/[^\s<>"'`)\]]+/g;
const NUMBER_RE = /\b(?:\d{1,3}(?:[.,]\d{3})+|\d+)(?:[.,]\d+)?%?/g;
const INLINE_CODE_RE = /`[^`\n]+`/g;
const LIST_MARKER_RE = /^\s*(?:[-*+•]\s+|\d+[.)]\s+|#{1,6}\s+)/;
const TABLE_LINE_RE = /^\s*\|/;
const MATH_LINE_RE = /[=<>≤≥≠≈∑∫√^×÷]/;
const LATEX_RE = /\$[^$\n]+\$|\\\(|\\\[|\\frac|\\sum|\\int/;

function normalizeUnit(text: string): string {
  return text.replace(/\s+/g, ' ').trim();
}

function hasNegation(text: string): boolean {
  return NEGATION_RE.test(text);
}

function hasDigit(text: string): boolean {
  return /\d/.test(text);
}

function hasUrlOrCode(text: string): boolean {
  URL_RE.lastIndex = 0;
  INLINE_CODE_RE.lastIndex = 0;
  return URL_RE.test(text) || INLINE_CODE_RE.test(text);
}

function hasMath(text: string): boolean {
  return LATEX_RE.test(text) || (MATH_LINE_RE.test(text) && (hasDigit(text) || /[a-zA-Z]/.test(text)));
}

/**
 * Classify each line as protected. Protected lines are never modified by ANY
 * operation: fenced code blocks, indented code, block quotes, tables, JSON /
 * structured literals, and lines that are part of a fenced block (including blank
 * lines inside it).
 */
export function classifyProtectedLines(lines: string[]): boolean[] {
  const n = lines.length;
  const prot = new Array<boolean>(n).fill(false);
  let fence: string | null = null;
  for (let i = 0; i < n; i++) {
    const line = lines[i] ?? '';
    const trimmed = line.trimStart();
    const fenceMatch = /^(`{3,}|~{3,})/.exec(trimmed);
    if (fence !== null) {
      prot[i] = true;
      if (fenceMatch && trimmed.startsWith(fence) && trimmed.slice(fence.length).trim() === '') {
        fence = null;
      }
      continue;
    }
    if (fenceMatch) {
      fence = fenceMatch[1] as string;
      prot[i] = true;
      continue;
    }
    if (trimmed.startsWith('>')) {
      prot[i] = true;
      continue;
    }
    if (/^(?: {4}|\t)\S/.test(line)) {
      prot[i] = true;
      continue;
    }
    if (TABLE_LINE_RE.test(line)) {
      prot[i] = true;
      continue;
    }
  }
  // JSON / structured literals: single-line or multi-line values that parse as JSON.
  for (let i = 0; i < n; i++) {
    if (prot[i]) continue;
    const trimmed = (lines[i] ?? '').trim();
    if (!(trimmed.startsWith('{') || trimmed.startsWith('['))) continue;
    let depth = 0;
    let inString = false;
    let escaped = false;
    for (let j = i; j < Math.min(n, i + 80); j++) {
      prot[i] = prot[i] || false;
      const segment = lines[j] ?? '';
      for (let k = 0; k < segment.length; k++) {
        const ch = segment[k];
        if (inString) {
          if (escaped) escaped = false;
          else if (ch === '\\') escaped = true;
          else if (ch === '"') inString = false;
        } else if (ch === '"') {
          inString = true;
        } else if (ch === '{' || ch === '[') {
          depth++;
        } else if (ch === '}' || ch === ']') {
          depth--;
        }
      }
      if (depth <= 0) {
        const candidate = lines.slice(i, j + 1).join('\n');
        try {
          JSON.parse(candidate);
          for (let m = i; m <= j; m++) prot[m] = true;
          i = j;
        } catch {
          // Not valid JSON: leave unprotected.
        }
        break;
      }
    }
  }
  return prot;
}

interface ProtectedElements {
  codeBlocks: string[];
  jsonBlocks: string[];
  urls: string[];
  numbers: string[];
  negativeLines: string[];
  inlineCode: string[];
  mathLines: string[];
}

function unique(values: string[]): string[] {
  return [...new Set(values)];
}

function extractProtectedElements(text: string): ProtectedElements {
  const lines = text.split('\n');
  const prot = classifyProtectedLines(lines);

  const codeBlocks = unique(text.match(/```[\s\S]*?```|~~~[\s\S]*?~~~/g) ?? []);
  // JSON blocks: contiguous protected ranges that start with { or [
  const jsonBlocks: string[] = [];
  let i = 0;
  while (i < lines.length) {
    if (prot[i] && /^\s*[{[]/.test(lines[i] ?? '')) {
      let j = i;
      while (j + 1 < lines.length && prot[j + 1] && !/^(\s*)(```|~~~)/.test(lines[j + 1] ?? '')) j++;
      const block = lines.slice(i, j + 1).join('\n').trim();
      try {
        JSON.parse(block);
        jsonBlocks.push(block);
      } catch {
        // fall through
      }
      i = j + 1;
    } else {
      i++;
    }
  }

  const urls = unique(text.match(URL_RE) ?? []);
  const numbers = unique(text.match(NUMBER_RE) ?? []);
  const negativeLines = unique(
    lines
      .map((l) => l.trim())
      .filter((l) => l.length > 0 && NEGATION_RE.test(l)),
  );
  const inlineCode = unique(
    (text.match(/`[^`\n]+`/g) ?? []).filter((s) => !s.startsWith('```') && s.length > 2),
  );
  const mathLines = unique(
    lines
      .map((l) => l.trim())
      .filter((l) => l.length > 0 && (LATEX_RE.test(l) || (MATH_LINE_RE.test(l) && hasDigit(l)))),
  );
  return { codeBlocks, jsonBlocks, urls, numbers, negativeLines, inlineCode, mathLines };
}

function countOccurrences(haystack: string, needle: string): number {
  if (!needle) return 0;
  let count = 0;
  let pos = 0;
  while (true) {
    const idx = haystack.indexOf(needle, pos);
    if (idx === -1) break;
    count++;
    pos = idx + needle.length;
  }
  return count;
}

/** Structural preservation checks (necessary, NOT sufficient for semantic equivalence). */
export function checkStructuralPreservation(original: string, candidate: string): StructuralCheck[] {
  const a = extractProtectedElements(original);
  const b = extractProtectedElements(candidate);
  const setCheck = (id: string, name: string, orig: string[], cand: string[]): StructuralCheck => {
    const candSet = new Set(cand);
    const missing = orig.filter((x) => !candSet.has(x));
    const total = orig.length;
    const passed = missing.length === 0;
    return {
      id,
      name,
      passed,
      detail: total === 0 ? 'None present in input' : `${total - missing.length}/${total} unique elements preserved${missing.length ? ` (missing: ${missing.slice(0, 3).join(', ')})` : ''}`,
    };
  };
  const blockCheck = (id: string, name: string, orig: string[], candidateText: string): StructuralCheck => {
    const missing = orig.filter((block) => countOccurrences(candidateText, block) < countOccurrences(original, block));
    return {
      id,
      name,
      passed: missing.length === 0,
      detail: orig.length === 0 ? 'None present in input' : `${orig.length - missing.length}/${orig.length} blocks preserved verbatim`,
    };
  };
  const negCand = new Set(candidate.split('\n').map((l) => l.trim()));
  const negMissing = a.negativeLines.filter((l) => !negCand.has(l));
  // Negative-instruction lines are never removed, so both unique set and line counts must hold.
  const negOrigCounts = new Map<string, number>();
  for (const l of original.split('\n').map((x) => x.trim())) if (a.negativeLines.includes(l)) negOrigCounts.set(l, (negOrigCounts.get(l) ?? 0) + 1);
  const negCandCounts = new Map<string, number>();
  for (const l of candidate.split('\n').map((x) => x.trim())) if (a.negativeLines.includes(l)) negCandCounts.set(l, (negCandCounts.get(l) ?? 0) + 1);
  const negCountLost = a.negativeLines.filter((l) => (negCandCounts.get(l) ?? 0) < (negOrigCounts.get(l) ?? 0));

  return [
    blockCheck('code-blocks', 'Fenced code blocks preserved verbatim', a.codeBlocks, candidate),
    blockCheck('json-blocks', 'JSON / structured blocks preserved verbatim', a.jsonBlocks, candidate),
    setCheck('urls', 'URLs preserved', a.urls, b.urls),
    setCheck('numbers', 'Numbers, dates and numerical constraints preserved', a.numbers, b.numbers),
    {
      id: 'negative-instructions',
      name: 'Negative instruction lines preserved verbatim',
      passed: negMissing.length === 0 && negCountLost.length === 0,
      detail: a.negativeLines.length === 0 ? 'None present in input' : `${negMissing.length + negCountLost.length === 0 ? `${a.negativeLines.length}/${a.negativeLines.length}` : `${a.negativeLines.length - negMissing.length - negCountLost.length}/${a.negativeLines.length}`} lines preserved`,
    },
    setCheck('inline-code', 'Inline code and identifiers preserved', a.inlineCode, b.inlineCode),
    setCheck('math', 'Mathematical expression lines preserved', a.mathLines, b.mathLines),
  ];
}

function splitParagraphs(lines: string[]): { start: number; end: number }[] {
  const paragraphs: { start: number; end: number }[] = [];
  let start = -1;
  for (let i = 0; i < lines.length; i++) {
    const blank = (lines[i] ?? '').trim() === '';
    if (!blank && start === -1) start = i;
    if (blank && start !== -1) {
      paragraphs.push({ start, end: i - 1 });
      start = -1;
    }
  }
  if (start !== -1) paragraphs.push({ start, end: lines.length - 1 });
  return paragraphs;
}

/** Split a line into sentences, keeping terminal punctuation with each sentence. */
export function splitSentences(text: string): string[] {
  const parts = text.split(/(?<=[.!?])\s+(?=[A-Z0-9"'“”‘’([])/);
  return parts.map((p) => p.trim()).filter((p) => p.length > 0);
}

function collapseSpacesOutsideCode(line: string): string {
  let result = '';
  let inCode = false;
  let buffer = '';
  const flush = () => {
    result += inCode ? buffer : buffer.replace(/[ \t]{2,}/g, ' ');
    buffer = '';
  };
  for (let i = 0; i < line.length; i++) {
    const ch = line[i] as string;
    if (ch === '`') {
      flush();
      inCode = !inCode;
      buffer += ch;
      if (!inCode) {
        flush();
      }
    } else {
      buffer += ch;
    }
  }
  flush();
  return result;
}

function shouldSkipForSemanticSafety(unit: string, mode: OptimisationMode): boolean {
  // Negative instructions are never removed by dedupe/boilerplate in any mode.
  if (hasNegation(unit)) return true;
  // Conservative mode also refuses to touch anything containing numbers, URLs, inline code or math.
  if (mode === 'conservative' && (hasDigit(unit) || hasUrlOrCode(unit) || hasMath(unit))) return true;
  return false;
}

interface OpResult {
  lines: string[];
  changes: OptimisationChange[];
  whitespaceEdits: number;
}

function makeChangeId(type: ChangeType, index: number): string {
  return `${type}-${index + 1}`;
}

function opTrimTrailing(lines: string[]): OpResult {
  const prot = classifyProtectedLines(lines);
  let edits = 0;
  const out = lines.map((line, i) => {
    if (prot[i]) return line;
    const trimmed = line.replace(/[ \t]+$/, '');
    if (trimmed !== line) edits++;
    return trimmed;
  });
  return { lines: out, changes: [], whitespaceEdits: edits };
}

function opCollapseSpaces(lines: string[]): OpResult {
  const prot = classifyProtectedLines(lines);
  let edits = 0;
  const out = lines.map((line, i) => {
    if (prot[i] || line.trim() === '') return line;
    const collapsed = collapseSpacesOutsideCode(line);
    if (collapsed !== line) edits++;
    return collapsed;
  });
  return { lines: out, changes: [], whitespaceEdits: edits };
}

function opDuplicateParagraphs(lines: string[], mode: OptimisationMode, minLength: number): OpResult {
  const prot = classifyProtectedLines(lines);
  const paragraphs = splitParagraphs(lines);
  const seen = new Set<string>();
  const remove = new Set<number>();
  const changes: OptimisationChange[] = [];
  for (const p of paragraphs) {
    let hasProtected = false;
    for (let i = p.start; i <= p.end; i++) if (prot[i]) hasProtected = true;
    if (hasProtected) continue;
    const text = lines.slice(p.start, p.end + 1).join('\n');
    const key = normalizeUnit(text);
    if (key.length < minLength) continue;
    if (shouldSkipForSemanticSafety(key, mode)) continue;
    if (seen.has(key)) {
      for (let i = p.start; i <= p.end; i++) remove.add(i);
      remove.add(p.end + 1); // collapse the separating blank line too
      changes.push({
        id: makeChangeId('duplicate-paragraph', changes.length),
        type: 'duplicate-paragraph',
        line: p.start + 1,
        removed: key.length > 240 ? `${key.slice(0, 240)}…` : key,
        reason: 'Exact duplicate of an earlier paragraph (first occurrence kept)',
      });
    } else {
      seen.add(key);
    }
  }
  if (remove.size === 0) return { lines, changes: [], whitespaceEdits: 0 };
  const out = lines.filter((_, i) => !remove.has(i));
  return { lines: out, changes, whitespaceEdits: 0 };
}

function opDuplicateLines(lines: string[], mode: OptimisationMode, minLength: number): OpResult {
  const prot = classifyProtectedLines(lines);
  const seen = new Set<string>();
  const out: string[] = [];
  const changes: OptimisationChange[] = [];
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i] ?? '';
    const trimmed = line.trim();
    if (prot[i] || trimmed === '' || LIST_MARKER_RE.test(line) || trimmed.startsWith('```')) {
      if (trimmed !== '' && !prot[i]) seen.add(trimmed);
      out.push(line);
      continue;
    }
    const key = normalizeUnit(trimmed);
    if (key.length >= minLength && /[a-zA-Z]/.test(key) && !shouldSkipForSemanticSafety(key, mode) && seen.has(key)) {
      changes.push({
        id: makeChangeId('duplicate-line', changes.length),
        type: 'duplicate-line',
        line: i + 1,
        removed: key.length > 240 ? `${key.slice(0, 240)}…` : key,
        reason: 'Exact duplicate line (first occurrence kept)',
      });
      continue;
    }
    seen.add(key);
    out.push(line);
  }
  return { lines: out, changes, whitespaceEdits: 0 };
}

function opDuplicateSentences(lines: string[], mode: OptimisationMode, minLength: number): OpResult {
  const prot = classifyProtectedLines(lines);
  const seen = new Set<string>();
  const out: string[] = [];
  const changes: OptimisationChange[] = [];
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i] ?? '';
    if (prot[i] || line.trim() === '') {
      out.push(line);
      continue;
    }
    const sentences = splitSentences(line);
    if (sentences.length <= 1) {
      const key = normalizeUnit(sentences[0] ?? '');
      if (key.length >= minLength && /[a-zA-Z]/.test(key) && !shouldSkipForSemanticSafety(key, mode)) seen.add(key);
      out.push(line);
      continue;
    }
    const kept: string[] = [];
    for (const sentence of sentences) {
      const key = normalizeUnit(sentence);
      if (
        key.length >= minLength &&
        /[a-zA-Z]/.test(key) &&
        !shouldSkipForSemanticSafety(key, mode) &&
        seen.has(key)
      ) {
        changes.push({
          id: makeChangeId('duplicate-sentence', changes.length),
          type: 'duplicate-sentence',
          line: i + 1,
          removed: key.length > 240 ? `${key.slice(0, 240)}…` : key,
          reason: 'Exact duplicate sentence (first occurrence kept)',
        });
      } else {
        if (key.length > 0) seen.add(key);
        kept.push(sentence);
      }
    }
    if (kept.length > 0) out.push(kept.join(' '));
  }
  return { lines: out, changes, whitespaceEdits: 0 };
}

function opBoilerplate(lines: string[], mode: OptimisationMode, phrases: string[]): OpResult {
  if (phrases.length === 0) return { lines, changes: [], whitespaceEdits: 0 };
  const prot = classifyProtectedLines(lines);
  const out: string[] = [];
  const changes: OptimisationChange[] = [];
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i] ?? '';
    if (prot[i] || line.trim() === '') {
      out.push(line);
      continue;
    }
    const sentences = splitSentences(line);
    const kept: string[] = [];
    for (const sentence of sentences) {
      const key = normalizeUnit(sentence);
      const lower = key.toLowerCase();
      const matches = phrases.some((p) => lower.startsWith(p));
      const effectivelyProtected = shouldSkipForSemanticSafety(key, mode) || hasDigit(key) || hasUrlOrCode(key) || hasMath(key);
      if (matches && !effectivelyProtected && /[a-zA-Z]/.test(key)) {
        changes.push({
          id: makeChangeId('boilerplate', changes.length),
          type: 'boilerplate',
          line: i + 1,
          removed: key.length > 240 ? `${key.slice(0, 240)}…` : key,
          reason: 'Matched an opt-in boilerplate phrase; no numbers, URLs, code or negation present',
        });
      } else {
        kept.push(sentence);
      }
    }
    if (kept.length > 0) out.push(kept.join(' '));
  }
  return { lines: out, changes, whitespaceEdits: 0 };
}

function opCollapseBlankLines(lines: string[], maxBlank: number): OpResult {
  const prot = classifyProtectedLines(lines);
  // Remove leading/trailing blank lines (outside protected blocks).
  let start = 0;
  let end = lines.length - 1;
  while (start <= end && (lines[start] ?? '').trim() === '' && !prot[start]) start++;
  while (end >= start && (lines[end] ?? '').trim() === '' && !prot[end]) end--;
  const out: string[] = [];
  let blankRun = 0;
  let edits = 0;
  for (let i = start; i <= end; i++) {
    const line = lines[i] ?? '';
    if (line.trim() === '' && !prot[i]) {
      blankRun++;
      if (blankRun <= maxBlank) out.push('');
      else edits++;
    } else {
      blankRun = 0;
      out.push(line);
    }
  }
  return { lines: out, changes: [], whitespaceEdits: edits };
}

/** Compute a line-level diff (LCS) between original and optimised text. */
export function computeLineDiff(originalText: string, optimisedText: string): DiffLine[] {
  const a = originalText.split('\n');
  const b = optimisedText.split('\n');
  const n = a.length;
  const m = b.length;
  if (n * m > 2_500_000) {
    // Fallback for very large inputs: simple set-based comparison.
    const bSet = new Set(b);
    const aSet = new Set(a);
    const out: DiffLine[] = [];
    a.forEach((text, i) => {
      if (!bSet.has(text)) out.push({ type: 'removed', text, oldLine: i + 1 });
    });
    b.forEach((text, i) => {
      if (!aSet.has(text)) out.push({ type: 'added', text, newLine: i + 1 });
    });
    return out;
  }
  const dp: Uint32Array[] = Array.from({ length: n + 1 }, () => new Uint32Array(m + 1));
  for (let i = n - 1; i >= 0; i--) {
    for (let j = m - 1; j >= 0; j--) {
      dp[i]![j] = a[i] === b[j] ? dp[i + 1]![j + 1]! + 1 : Math.max(dp[i + 1]![j]!, dp[i]![j + 1]!);
    }
  }
  const out: DiffLine[] = [];
  let i = 0;
  let j = 0;
  while (i < n && j < m) {
    if (a[i] === b[j]) {
      out.push({ type: 'same', text: a[i] as string, oldLine: i + 1, newLine: j + 1 });
      i++;
      j++;
    } else if (dp[i + 1]![j]! >= dp[i]![j + 1]!) {
      out.push({ type: 'removed', text: a[i] as string, oldLine: i + 1 });
      i++;
    } else {
      out.push({ type: 'added', text: b[j] as string, newLine: j + 1 });
      j++;
    }
  }
  while (i < n) {
    out.push({ type: 'removed', text: a[i] as string, oldLine: i + 1 });
    i++;
  }
  while (j < m) {
    out.push({ type: 'added', text: b[j] as string, newLine: j + 1 });
    j++;
  }
  return out;
}

const MAX_RECORDED_CHANGES = 1500;

export function optimisePrompt(text: string, options: OptimisationOptions): OptimisationResult {
  const t = THRESHOLDS[options.mode];
  const normalizedOriginal = text.replace(/\r\n?/g, '\n');
  const originalText = normalizedOriginal;
  let lines = [...normalizedOriginal.split('\n')];
  const allChanges: OptimisationChange[] = [];
  const skipped: string[] = [];
  let whitespaceEdits = 0;

  const apply = (
    label: string,
    fn: (current: string[]) => OpResult,
    enabled: boolean,
  ) => {
    if (!enabled) return;
    const result = fn(lines);
    const candidate = result.lines.join('\n').replace(/^\n+|\n+$/g, '');
    const checks = checkStructuralPreservation(originalText, candidate);
    if (checks.every((c) => c.passed)) {
      lines = result.lines;
      whitespaceEdits += result.whitespaceEdits;
      for (const ch of result.changes) {
        if (allChanges.length < MAX_RECORDED_CHANGES) {
          allChanges.push({ ...ch, id: `change-${allChanges.length + 1}` });
        }
      }
    } else {
      skipped.push(label);
    }
  };

  apply('trim trailing whitespace', opTrimTrailing, options.trimTrailingWhitespace);
  apply('collapse repeated spaces', opCollapseSpaces, options.collapseSpaces);
  apply('remove duplicate paragraphs', (ls) => opDuplicateParagraphs(ls, options.mode, t.paragraphMin), options.removeDuplicateParagraphs);
  apply('remove duplicate lines', (ls) => opDuplicateLines(ls, options.mode, t.lineMin), options.removeDuplicateLines);
  apply('remove duplicate sentences', (ls) => opDuplicateSentences(ls, options.mode, t.sentenceMin), options.removeDuplicateSentences);
  const phrases = options.removeBoilerplate
    ? [...BUILTIN_BOILERPLATE_PHRASES, ...options.customBoilerplatePhrases.map((p) => p.trim().toLowerCase()).filter((p) => p.length > 0)]
    : [];
  apply('remove boilerplate sentences', (ls) => opBoilerplate(ls, options.mode, phrases), options.removeBoilerplate);
  apply('collapse blank lines', (ls) => opCollapseBlankLines(ls, t.maxBlankLines), options.collapseBlankLines);

  const optimisedText = lines.join('\n').replace(/^\n+|\n+$/g, '');
  const checks = checkStructuralPreservation(originalText, optimisedText);
  const diff = computeLineDiff(originalText, optimisedText);

  const notes = [
    'Structural checks confirm that protected elements still exist in the output; they cannot prove that the remaining text has the same meaning.',
    'No text is rephrased or generated. Only exact duplicates, whitespace and (if enabled) recognised boilerplate sentences are removed.',
    'The original prompt is kept in memory so the optimisation can be undone by restoring or by changing options.',
  ];
  if (skipped.length > 0) notes.push(`Operations skipped after a structural check failed: ${skipped.join(', ')}.`);

  return {
    mode: options.mode,
    options,
    originalText,
    optimisedText,
    originalLineCount: originalText === '' ? 0 : originalText.split('\n').length,
    optimisedLineCount: optimisedText === '' ? 0 : optimisedText.split('\n').length,
    changes: allChanges,
    changesTruncated: allChanges.length >= MAX_RECORDED_CHANGES,
    whitespaceEdits,
    skippedOperations: skipped,
    diff,
    checks,
    allChecksPassed: checks.every((c) => c.passed),
    semanticEquivalenceEstablished: false,
    notes,
  };
}
