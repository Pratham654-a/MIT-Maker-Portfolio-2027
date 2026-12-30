/**
 * Real browser-side token counting using js-tiktoken (pure JS port of OpenAI's
 * open-source tiktoken). Rank tables are bundled locally by the bundler, so no
 * network request is made to count tokens. If the tokenizer fails to load or
 * encode, an explicit TokenizerError is thrown - counts are never invented.
 */
import type { Tiktoken } from 'js-tiktoken/lite';

export const SUPPORTED_ENCODINGS = ['cl100k_base', 'o200k_base'] as const;
export type TokenEncoding = (typeof SUPPORTED_ENCODINGS)[number];

export class TokenizerError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'TokenizerError';
  }
}

const cache = new Map<TokenEncoding, Promise<Tiktoken>>();

async function createTokenizer(encoding: TokenEncoding): Promise<Tiktoken> {
  try {
    if (encoding !== 'cl100k_base' && encoding !== 'o200k_base') {
      throw new Error('unsupported encoding');
    }
    const { Tiktoken: TiktokenCtor } = await import('js-tiktoken/lite');
    if (encoding === 'cl100k_base') {
      const { default: ranks } = await import('js-tiktoken/ranks/cl100k_base');
      return new TiktokenCtor(ranks);
    }
    const { default: ranks } = await import('js-tiktoken/ranks/o200k_base');
    return new TiktokenCtor(ranks);
  } catch (err) {
    const reason = err instanceof Error ? err.message : String(err);
    throw new TokenizerError(
      `Tokenizer "${encoding}" could not be loaded in this browser (${reason}). Token counts are unavailable rather than estimated.`,
    );
  }
}

/** Lazily load (and cache) a tokenizer encoding. */
export function loadTokenizer(encoding: TokenEncoding): Promise<Tiktoken> {
  let pending = cache.get(encoding);
  if (!pending) {
    pending = createTokenizer(encoding);
    cache.set(encoding, pending);
    // Allow a later retry if loading failed (e.g. transient chunk load error).
    pending.catch(() => cache.delete(encoding));
  }
  return pending;
}

/** Count tokens for text with the real tokenizer. Empty text -> 0 tokens. */
export async function countTokens(text: string, encoding: TokenEncoding): Promise<number> {
  const enc = await loadTokenizer(encoding);
  try {
    return enc.encode(text).length;
  } catch (err) {
    const reason = err instanceof Error ? err.message : String(err);
    throw new TokenizerError(`Tokenization failed with "${encoding}": ${reason}`);
  }
}

/** Encode text into token ids (used internally by tests and debugging). */
export async function encodeText(text: string, encoding: TokenEncoding): Promise<number[]> {
  const enc = await loadTokenizer(encoding);
  return enc.encode(text);
}

export function isTokenEncoding(value: unknown): value is TokenEncoding {
  return typeof value === 'string' && (SUPPORTED_ENCODINGS as readonly string[]).includes(value);
}
