import { describe, expect, it } from 'vitest';
import {
  checkStructuralPreservation,
  classifyProtectedLines,
  computeLineDiff,
  defaultOptionsForMode,
  optimisePrompt,
  splitSentences,
  type OptimisationOptions,
} from '../src/engine/optimizer';
import { countTokens } from '../src/engine/tokenizer';

const SAMPLE = [
  'You are a careful research assistant analyzing enterprise documents.',
  '',
  'Summarise the attached quarterly report in five bullet points and keep every figure exact.',
  'Summarise the attached quarterly report in five bullet points and keep every figure exact.',
  '',
  'Please note that the total budget must never exceed 45000 USD for 2026.',
  'The service endpoint is https://example.org/api/v2/reports and the limit is 250 requests.',
  'Do not include personal data in the summary.',
  'Do not include personal data in the summary.',
  '',
  '```json',
  '{ "max_tokens": 800, "temperature": 0 }',
  '{ "max_tokens": 800, "temperature": 0 }',
  '```',
  '',
  '{',
  '  "strict": true,',
  '  "retries": 2',
  '}',
  '',
  '> Quoted material: keep this exactly as written.',
  '> Quoted material: keep this exactly as written.',
  '',
  '    indented_code_block(x, y)   ',
  '',
  'Thank you for your understanding.   ',
  'Thank you for your understanding.',
  '',
  '',
  '',
  'Final line.',
].join('\n');

function opts(mode: OptimisationOptions['mode'], patch: Partial<OptimisationOptions> = {}): OptimisationOptions {
  return { ...defaultOptionsForMode(mode), ...patch };
}

describe('prompt optimisation: conservative mode', () => {
  const result = optimisePrompt(SAMPLE, opts('conservative'));

  it('removes exact duplicate long lines but keeps one copy', () => {
    const occurrences = result.optimisedText.split('\n').filter((l) => l.trim() === 'Summarise the attached quarterly report in five bullet points and keep every figure exact.');
    expect(occurrences).toHaveLength(1);
    expect(result.changes.some((c) => c.type === 'duplicate-line')).toBe(true);
  });

  it('never modifies code blocks, JSON, block quotes or indented code', () => {
    expect(result.optimisedText).toContain('```json\n{ "max_tokens": 800, "temperature": 0 }\n{ "max_tokens": 800, "temperature": 0 }\n```');
    expect(result.optimisedText).toContain('{\n  "strict": true,\n  "retries": 2\n}');
    expect(result.optimisedText).toContain('> Quoted material: keep this exactly as written.\n> Quoted material: keep this exactly as written.');
    expect(result.optimisedText).toContain('    indented_code_block(x, y)   ');
  });

  it('keeps every negative instruction line, even exact duplicates', () => {
    const neg = result.optimisedText.split('\n').filter((l) => l.trim() === 'Do not include personal data in the summary.');
    expect(neg).toHaveLength(2);
  });

  it('preserves numbers, URLs and constraints', () => {
    for (const needle of ['45000', '2026', '250', 'https://example.org/api/v2/reports', 'never exceed']) {
      expect(result.optimisedText).toContain(needle);
    }
    expect(result.allChecksPassed).toBe(true);
    expect(result.checks.every((c) => c.passed)).toBe(true);
    expect(result.semanticEquivalenceEstablished).toBe(false);
  });

  it('does not collapse in-line repeated spaces in conservative mode', () => {
    const spaced = 'Keep    these    spaces in conservative mode please.';
    const r = optimisePrompt(spaced, opts('conservative'));
    expect(r.optimisedText).toBe(spaced);
  });

  it('trims trailing whitespace only on unprotected lines', () => {
    expect(result.optimisedText).toContain('You are a careful research assistant analyzing enterprise documents.\n');
    expect(result.optimisedText).not.toMatch(/understanding\. {3}\n/);
    expect(result.optimisedText).toContain('    indented_code_block(x, y)   ');
  });

  it('collapses blank-line runs to at most two blank lines', () => {
    expect(result.optimisedText).not.toMatch(/\n{4,}/);
    expect(result.whitespaceEdits).toBeGreaterThan(0);
  });
});

describe('prompt optimisation: balanced mode', () => {
  it('removes repeated sentences across lines', () => {
    const text = [
      'The first opening sentence introduces the policy clearly.',
      'Another separate opening sentence is written here. The repeated policy sentence must appear only once in the end.',
      'A third independent opening sentence appears now. The repeated policy sentence must appear only once in the end.',
    ].join('\n');
    const conservative = optimisePrompt(text, opts('conservative'));
    expect(conservative.optimisedText.split('The repeated policy sentence must appear only once in the end.').length - 1).toBe(2);
    const balanced = optimisePrompt(text, opts('balanced'));
    // "The repeated policy sentence..." occurs twice in input; one should be removed.
    expect(balanced.optimisedText.split('The repeated policy sentence must appear only once in the end.').length - 1).toBe(1);
    expect(balanced.changes.some((c) => c.type === 'duplicate-sentence')).toBe(true);
    expect(balanced.allChecksPassed).toBe(true);
  });

  it('collapses repeated in-line spaces outside inline code', () => {
    const text = 'Please    summarise the report and keep `exact   code` unchanged today.';
    const r = optimisePrompt(text, opts('balanced'));
    expect(r.optimisedText).toBe('Please summarise the report and keep `exact   code` unchanged today.');
  });

  it('does not remove boilerplate by default', () => {
    const text = 'It is important to note that the report should remain concise and clear.\nActual content follows here.';
    const r = optimisePrompt(text, opts('balanced'));
    expect(r.optimisedText).toContain('It is important to note that');
  });

  it('leaves clean text byte-identical', () => {
    const text = 'The quick brown fox jumps over the lazy dog.';
    const r = optimisePrompt(text, opts('balanced'));
    expect(r.optimisedText).toBe(text);
    expect(r.changes).toHaveLength(0);
  });
});

describe('prompt optimisation: aggressive mode and opt-in boilerplate', () => {
  it('removes recognised boilerplate sentences but keeps those with numbers or negation', () => {
    const text = [
      'It is important to note that the report should remain concise and clear.',
      'Please note that the budget must not exceed 5000 USD in total.',
      'Do not remove this warning under any circumstances at all.',
      'The quarterly analysis covers three regions and two product lines.',
    ].join('\n');
    const r = optimisePrompt(text, opts('aggressive', { removeBoilerplate: true }));
    expect(r.optimisedText).not.toContain('It is important to note that');
    expect(r.optimisedText).toContain('Please note that the budget must not exceed 5000 USD in total.');
    expect(r.optimisedText).toContain('Do not remove this warning under any circumstances at all.');
    expect(r.changes.some((c) => c.type === 'boilerplate')).toBe(true);
    expect(r.allChecksPassed).toBe(true);
  });

  it('supports custom boilerplate phrases when explicitly enabled', () => {
    const text = 'Per our internal template, please acknowledge this message. Section one contains the actual analysis.';
    const disabled = optimisePrompt(text, opts('aggressive', { removeBoilerplate: false }));
    expect(disabled.optimisedText).toBe(text);
    const enabled = optimisePrompt(text, opts('aggressive', { removeBoilerplate: true, customBoilerplatePhrases: ['Per our internal template'] }));
    expect(enabled.optimisedText).toBe('Section one contains the actual analysis.');
  });

  it('is reversible: toggling boilerplate off restores the original text', () => {
    const text = 'It is important to note that the report should remain concise and clear.\nSection two has real content.';
    const on = optimisePrompt(text, opts('aggressive', { removeBoilerplate: true }));
    expect(on.optimisedText).not.toBe(text);
    const off = optimisePrompt(text, opts('aggressive', { removeBoilerplate: false }));
    expect(off.optimisedText).toBe(text);
  });

  it('never dedupes negative instruction lines even in aggressive mode', () => {
    const text = 'Never invent token counts or fabricate measurements in any report.\nNever invent token counts or fabricate measurements in any report.';
    const r = optimisePrompt(text, opts('aggressive'));
    expect(r.optimisedText.split('\n').filter((l) => l.trim().startsWith('Never invent')).length).toBe(2);
  });
});

describe('structural preservation checks and diff', () => {
  it('detects a removed URL or number', () => {
    const original = 'Visit https://example.org/docs for details about the 4500 token limit.';
    const tampered = 'Visit https://evil.example/docs for details about the 4500 token limit.';
    const checks = checkStructuralPreservation(original, tampered);
    const urlCheck = checks.find((c) => c.id === 'urls');
    expect(urlCheck?.passed).toBe(false);
    expect(checks.find((c) => c.id === 'numbers')?.passed).toBe(true);
  });

  it('classifies fenced blocks, quotes, JSON and indented code as protected', () => {
    const lines = ['text', '```', 'inside', '', '```', '{ "a": 1 }', '> quote', '    indented', 'plain'];
    const prot = classifyProtectedLines(lines);
    expect(prot).toEqual([false, true, true, true, true, true, true, true, false]);
  });

  it('produces a line diff that marks removed repeats and added trimmed lines', () => {
    const original = 'alpha   \nbeta\nbeta';
    const optimised = 'alpha\nbeta';
    const diff = computeLineDiff(original, optimised);
    expect(diff.filter((d) => d.type === 'removed').map((d) => d.text)).toEqual(['alpha   ', 'beta']);
    expect(diff.filter((d) => d.type === 'added').map((d) => d.text)).toEqual(['alpha']);
    expect(diff.filter((d) => d.type === 'same').map((d) => d.text)).toEqual(['beta']);
  });

  it('splits sentences without breaking decimals', () => {
    expect(splitSentences('The value is 3.14 today. Next sentence follows!')).toEqual(['The value is 3.14 today.', 'Next sentence follows!']);
  });

  it('handles empty input gracefully', () => {
    const r = optimisePrompt('', opts('balanced'));
    expect(r.optimisedText).toBe('');
    expect(r.changes).toHaveLength(0);
    expect(r.allChecksPassed).toBe(true);
  });
});

describe('optimisation measured by the real tokenizer', () => {
  it('reduces measured tokens on the sample prompt and matches counts after actual transformations', async () => {
    const result = optimisePrompt(SAMPLE, opts('balanced'));
    const before = await countTokens(result.originalText, 'o200k_base');
    const after = await countTokens(result.optimisedText, 'o200k_base');
    expect(before).toBeGreaterThan(after);
    expect(after).toBeGreaterThan(0);
    // No hardcoded percentages: recompute from the actual counts.
    const reduction = (before - after) / before;
    expect(reduction).toBeGreaterThan(0);
    expect(reduction).toBeLessThan(0.5);
  });
});
