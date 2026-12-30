import { describe, expect, it } from 'vitest';
import { countTokens, encodeText, SUPPORTED_ENCODINGS, TokenizerError, isTokenEncoding } from '../src/engine/tokenizer';
import { Tiktoken } from 'js-tiktoken/lite';
import cl100kRanks from 'js-tiktoken/ranks/cl100k_base';
import o200kRanks from 'js-tiktoken/ranks/o200k_base';

describe('real tokenizer (js-tiktoken)', () => {
  it('exposes only bundled encodings', () => {
    expect([...SUPPORTED_ENCODINGS]).toEqual(['cl100k_base', 'o200k_base']);
    expect(isTokenEncoding('cl100k_base')).toBe(true);
    expect(isTokenEncoding('p50k_base')).toBe(false);
  });

  it('counts tokens exactly like the reference Tiktoken implementation', async () => {
    const text = 'Velora TokenLab measures real tokens: 12345, naïve café, 你好世界, and https://example.org/research.';
    const refCl = new Tiktoken(cl100kRanks);
    const refO = new Tiktoken(o200kRanks);
    expect(await countTokens(text, 'cl100k_base')).toBe(refCl.encode(text).length);
    expect(await countTokens(text, 'o200k_base')).toBe(refO.encode(text).length);
  });

  it('returns 0 for empty text and is deterministic', async () => {
    expect(await countTokens('', 'cl100k_base')).toBe(0);
    expect(await countTokens('', 'o200k_base')).toBe(0);
    const a = await countTokens('Deterministic token counting works.', 'o200k_base');
    const b = await countTokens('Deterministic token counting works.', 'o200k_base');
    expect(a).toBe(b);
    expect(a).toBeGreaterThan(3);
  });

  it('encodes ids consistently with the count', async () => {
    const text = 'Token ids should match the reported count. '.repeat(20);
    for (const enc of SUPPORTED_ENCODINGS) {
      const ids = await encodeText(text, enc);
      expect(ids.length).toBe(await countTokens(text, enc));
      expect(ids.every((n) => Number.isInteger(n) && n >= 0)).toBe(true);
    }
  });

  it('rejects unsupported encodings with an honest error instead of guessing', async () => {
    await expect(countTokens('hello', 'bogus_encoding' as never)).rejects.toBeInstanceOf(TokenizerError);
  });
});
