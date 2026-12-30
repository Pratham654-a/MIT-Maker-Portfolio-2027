import { useDeferredValue, useEffect, useMemo, useRef, useState } from 'react';
import { Check, Copy, Download, FileText, Info, RotateCcw, Sparkles, Undo2, X } from 'lucide-react';
import {
  MODE_DESCRIPTIONS,
  optimisePrompt,
  defaultOptionsForMode,
  type ChangeType,
  type OptimisationMode,
  type OptimisationOptions,
} from '../engine/optimizer';
import { computePromptSavings } from '../engine/finance';
import { SUPPORTED_ENCODINGS, countTokens, type TokenEncoding } from '../engine/tokenizer';
import { useExperiment } from '../store/ExperimentContext';
import { copyToClipboard, downloadTextFile } from '../lib/download';
import { Alert, Badge, Disclosure, Kpi, PageHeader, Panel, Segmented, StatRow, Toggle } from '../components/ui';

const EXAMPLES: { label: string; button: string; text: string }[] = [
  {
    label: 'Enterprise analysis prompt',
    button: 'Example: analysis',
    text: [
      'You are a careful research assistant analyzing enterprise documents.',
      '',
      'It is important to note that the attached report should be summarized clearly.',
      'Summarise the attached quarterly report in five bullet points and keep every figure exact.',
      'It is important to note that the attached report should be summarized clearly.',
      'Summarise the attached quarterly report in five bullet points and keep every figure exact.',
      '',
      'Please note that the total budget must never exceed 45000 USD for fiscal year 2026, and the service level agreement requires a response within 250 milliseconds.',
      'The source endpoint is https://example.org/api/v2/reports and must be preserved exactly.',
      '',
      'Do not include personal data, credentials, or customer names in the summary. Do not fabricate numbers that are not present in the source document.',
      'The summary must call out any region whose spending changed by more than 8 percent between Q2 and Q3 in 2026. The summary must call out any region whose spending changed by more than 8 percent between Q2 and Q3 in 2026.',
      '',
      'Return the result as JSON with the keys "summary" and "risks", and keep the schema below unchanged:',
      '',
      '```json',
      '{',
      '  "summary": "string",',
      '  "risks": ["string"],',
      '  "max_tokens": 800',
      '}',
      '```',
      '',
      '> Quoted policy clause: figures in the appendix are audited and must be cited verbatim.',
      '',
      '    # indented code must stay exactly as written',
      '    def audit(row): return row["region"], row["spend"]',
      '',
      'Thank you for your careful analysis.   ',
      '',
      '',
      '',
      'Thank you for your careful analysis.',
      'End of instructions.',
    ].join('\n'),
  },
  {
    label: 'Messy whitespace + duplicates',
    button: 'Example: messy draft',
    text: [
      '   Draft a project plan for migrating the billing service to the new region.   ',
      '',
      '',
      '',
      'Draft a project plan for migrating the billing service to the new region.',
      '',
      'The plan must keep the migration window on 2026-11-14 and the rollback budget under 12000 USD.   ',
      'The plan must keep the migration window on 2026-11-14 and the rollback budget under 12000 USD.   ',
      '',
      'It is important to note that the plan should be concise and structured.',
      'Break the migration into phases with explicit owners.    Break the migration into phases with explicit owners.',
      'Include a risk register with likelihood and impact for each risk. Include a rollback checklist with named approvers.',
    ].join('\n'),
  },
];

const CHANGE_LABELS: Record<ChangeType, string> = {
  'duplicate-paragraph': 'Duplicate paragraph',
  'duplicate-line': 'Duplicate line',
  'duplicate-sentence': 'Duplicate sentence',
  boilerplate: 'Boilerplate',
};

function countWords(text: string): number {
  const trimmed = text.trim();
  return trimmed ? trimmed.split(/\s+/).length : 0;
}

function buildAnalysisReport(result: ReturnType<typeof optimisePrompt>, tokens: { original: number; optimised: number } | null, encoding: TokenEncoding): string {
  const lines: string[] = [];
  lines.push('TokenFlux — prompt optimisation analysis');
  lines.push(`Mode: ${result.mode}`);
  lines.push(`Encoding: ${encoding}`);
  if (tokens) {
    lines.push(`Measured tokens: ${tokens.original} -> ${tokens.optimised} (saved ${tokens.original - tokens.optimised})`);
  }
  lines.push(`Characters: ${result.originalText.length} -> ${result.optimisedText.length}`);
  lines.push(`Lines: ${result.originalLineCount} -> ${result.optimisedLineCount}`);
  lines.push(`Whitespace edits: ${result.whitespaceEdits}`);
  lines.push(`Changes recorded: ${result.changes.length}${result.changesTruncated ? ' (truncated)' : ''}`);
  lines.push('');
  lines.push('Structural checks:');
  for (const c of result.checks) lines.push(`- [${c.passed ? 'PASS' : 'FAIL'}] ${c.name}: ${c.detail}`);
  lines.push('');
  lines.push('Semantic equivalence established: NO. Structural transformations cannot prove meaning was preserved.');
  lines.push('');
  lines.push('Recorded changes (removed text omitted from this log):');
  for (const c of result.changes) lines.push(`- line ${c.line} [${c.type}] ${c.reason}`);
  if (result.skippedOperations.length > 0) {
    lines.push('');
    lines.push('Skipped or guarded operations:');
    for (const s of result.skippedOperations) lines.push(`- ${s}`);
  }
  lines.push('');
  lines.push('Prompt text is not included in this analysis log.');
  return lines.join('\n');
}

export default function TokenOptimiser() {
  const { config, pricing, encoding, setEncoding, promptStats, setPromptStats, toast } = useExperiment();
  const [text, setText] = useState('');
  const [history, setHistory] = useState<string[]>([]);
  const lastHistoryAtRef = useRef(0);
  const [mode, setMode] = useState<OptimisationMode>('balanced');
  const [options, setOptions] = useState<OptimisationOptions>(() => defaultOptionsForMode('balanced'));
  const [phrasesText, setPhrasesText] = useState('');
  const [showRemovedContext, setShowRemovedContext] = useState(true);
  const [copied, setCopied] = useState(false);
  const [tokens, setTokens] = useState<{
    loading: boolean;
    error: string | null;
    original: number | null;
    optimised: number | null;
    encoding: TokenEncoding;
  }>({ loading: false, error: null, original: null, optimised: null, encoding });

  const deferredText = useDeferredValue(text);
  const customPhrases = useMemo(
    () =>
      phrasesText
        .split(/\r?\n/)
        .map((s) => s.trim())
        .filter(Boolean)
        .slice(0, 20),
    [phrasesText],
  );
  const effectiveOptions = useMemo<OptimisationOptions>(
    () => ({ ...options, mode, customBoilerplatePhrases: customPhrases }),
    [options, mode, customPhrases],
  );
  const result = useMemo(() => optimisePrompt(deferredText, effectiveOptions), [deferredText, effectiveOptions]);
  const hasText = deferredText.trim().length > 0;

  useEffect(() => {
    if (deferredText.length === 0) {
      setTokens({ loading: false, error: null, original: null, optimised: null, encoding });
      return;
    }
    let cancelled = false;
    setTokens((prev) => ({ loading: true, error: null, original: prev.encoding === encoding ? prev.original : null, optimised: prev.encoding === encoding ? prev.optimised : null, encoding }));
    const timer = window.setTimeout(() => {
      Promise.all([countTokens(result.originalText, encoding), countTokens(result.optimisedText, encoding)])
        .then(([original, optimised]) => {
          if (cancelled) return;
          setTokens({ loading: false, error: null, original, optimised, encoding });
        })
        .catch((err: unknown) => {
          if (cancelled) return;
          setTokens({ loading: false, error: err instanceof Error ? err.message : String(err), original: null, optimised: null, encoding });
        });
    }, 160);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [result.originalText, result.optimisedText, deferredText, encoding]);

  // Publish token-only statistics for the research report. Prompt text never leaves this component.
  // A ref tracks the last published stats so this effect never re-triggers itself in a loop.
  const promptStatsRef = useRef(promptStats);
  useEffect(() => {
    promptStatsRef.current = promptStats;
  }, [promptStats]);
  useEffect(() => {
    if (tokens.loading || tokens.error) return;
    const current = promptStatsRef.current;
    if (tokens.original === null || tokens.optimised === null) {
      if (deferredText.length === 0 && current !== null) setPromptStats(null);
      return;
    }
    const saved = tokens.original - tokens.optimised;
    const reduction = tokens.original > 0 ? saved / tokens.original : null;
    if (
      current &&
      current.encoding === encoding &&
      current.mode === result.mode &&
      current.originalTokens === tokens.original &&
      current.optimisedTokens === tokens.optimised &&
      current.tokensSaved === saved &&
      current.reductionFraction === reduction
    ) {
      return;
    }
    setPromptStats({
      encoding,
      mode: result.mode,
      originalTokens: tokens.original,
      optimisedTokens: tokens.optimised,
      tokensSaved: saved,
      reductionFraction: reduction,
    });
  }, [tokens, encoding, result.mode, deferredText.length, setPromptStats]);

  const tokensReady = tokens.original !== null && tokens.optimised !== null && !tokens.loading && !tokens.error;
  const savings = useMemo(() => {
    if (!tokensReady) return null;
    return computePromptSavings(tokens.original as number, tokens.optimised as number, pricing.inputPricePerMillion, config.workload.currency);
  }, [tokensReady, tokens.original, tokens.optimised, pricing.inputPricePerMillion, config.workload.currency]);

  const updateOption = <K extends keyof OptimisationOptions>(key: K, value: OptimisationOptions[K]) => {
    setOptions((prev) => ({ ...prev, [key]: value }));
  };

  const changeMode = (next: OptimisationMode) => {
    setMode(next);
    setOptions(defaultOptionsForMode(next));
  };

  /** Edit the prompt while coalescing keystrokes into undo steps. */
  const handleTextChange = (next: string) => {
    const now = Date.now();
    if (now - lastHistoryAtRef.current > 700) {
      setHistory((h) => (h[h.length - 1] === text ? h : [...h.slice(-29), text]));
    }
    lastHistoryAtRef.current = now;
    setText(next);
    setCopied(false);
  };

  const loadExample = (value: string) => {
    if (text !== value) setHistory((h) => (h[h.length - 1] === text ? h : [...h.slice(-29), text]));
    lastHistoryAtRef.current = 0;
    setText(value);
    setCopied(false);
  };

  const handleUndo = () => {
    if (history.length === 0) return;
    const prev = history[history.length - 1]!;
    setHistory((h) => h.slice(0, -1));
    setText(prev);
    setCopied(false);
    lastHistoryAtRef.current = Date.now();
    toast('Undid the last prompt edit.', 'info');
  };

  const handleCopy = async () => {
    const ok = await copyToClipboard(result.optimisedText);
    if (ok) {
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1800);
      toast('Optimised prompt copied to clipboard.', 'success');
    } else {
      toast('Clipboard is unavailable in this browser. Select the output and copy manually.', 'warn');
    }
  };

  const handleReset = () => {
    setText('');
    setHistory([]);
    setPhrasesText('');
    lastHistoryAtRef.current = 0;
    setCopied(false);
    setPromptStats(null);
    toast('Prompt workspace cleared.', 'info');
  };

  const failedChecks = result.checks.filter((c) => !c.passed);
  const completeDiff = result.diff;
  const visibleDiff = completeDiff.slice(0, 400);
  const optimisedRows = showRemovedContext ? visibleDiff : visibleDiff.filter((l) => l.type !== 'removed');
  const visibleChanges = result.changes.slice(0, 40);
  const tokensSaved = savings?.tokensSaved ?? null;
  const lengthened = tokensReady && (tokens.original as number) < (tokens.optimised as number);

  return (
    <div className="fade-in">
      <PageHeader
        title="Token Optimiser"
        description="Deterministic, on-device prompt compression: real token counts from a bundled tokenizer plus structural text clean-up you can inspect side by side. No prompt text is sent anywhere or saved to storage."
        actions={
          <>
            <button type="button" className="btn btn-secondary btn-sm" onClick={handleUndo} disabled={history.length === 0} title="Undo the last prompt edit">
              <Undo2 size={13} /> Undo
            </button>
            <button type="button" className="btn btn-secondary btn-sm" onClick={handleReset}>
              <RotateCcw size={13} /> Reset workspace
            </button>
            <button type="button" className="btn btn-primary btn-sm" onClick={() => loadExample(EXAMPLES[0]!.text)}>
              <Sparkles size={13} /> Load example
            </button>
          </>
        }
      />

      {/* Side-by-side original (editable) and optimised (read-only, highlighted differences) */}
      <div className="grid gap-4 xl:grid-cols-2">
        <Panel
          title="Original prompt — editable"
          subtitle="Paste or type any prompt. Processing stays in this tab; text is never uploaded or persisted. Protected blocks (code, JSON, quotes, numbers, URLs) are copied through."
          actions={
            <div className="flex flex-wrap items-center gap-1.5">
              {EXAMPLES.map((ex) => (
                <button key={ex.label} type="button" className="btn btn-secondary btn-sm" onClick={() => loadExample(ex.text)} title={ex.label}>
                  {ex.button}
                </button>
              ))}
            </div>
          }
        >
          <label htmlFor="prompt-original" className="sr-only">
            Original prompt text
          </label>
          <textarea
            id="prompt-original"
            aria-label="Original prompt text"
            className="input min-h-[320px] resize-y font-mono text-[12.5px] leading-relaxed"
            placeholder="Paste a system prompt, instruction block or template here…"
            value={text}
            spellCheck={false}
            onChange={(e) => handleTextChange(e.target.value)}
          />
          <div className="mt-2 flex flex-wrap items-center justify-between gap-2 text-[11.5px] text-faint">
            <span>
              {text.length.toLocaleString('en-US')} characters · {countWords(text).toLocaleString('en-US')} words · {text ? text.split('\n').length : 0} lines
              {history.length > 0 ? ` · ${history.length} undo step${history.length === 1 ? '' : 's'}` : ''}
            </span>
            <label className="flex items-center gap-2">
              <span className="field-label mb-0">Tokenizer encoding</span>
              <select
                aria-label="Tokenizer encoding"
                className="input w-auto cursor-pointer py-1 text-[12px]"
                value={encoding}
                onChange={(e) => setEncoding(e.target.value as TokenEncoding)}
              >
                {SUPPORTED_ENCODINGS.map((enc) => (
                  <option key={enc} value={enc}>
                    {enc}
                  </option>
                ))}
              </select>
            </label>
          </div>
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            The tokenizer is bundled locally (<span className="mono">js-tiktoken</span>, <span className="mono">cl100k_base</span> and <span className="mono">o200k_base</span>{' '}
            vocabularies) and loads lazily on first use. Token counts apply to these encodings, not every proprietary model tokenizer.
          </p>
        </Panel>

        <Panel
          title="Optimised prompt — highlighted differences"
          subtitle={`Read-only result under the current options. Removed lines are shown struck-through for review and are not part of the output.${completeDiff.length > visibleDiff.length ? ` Highlighting is limited to the first ${visibleDiff.length} of ${completeDiff.length} diff rows.` : ''}`}
          actions={
            <>
              <button type="button" className="btn btn-secondary btn-sm" onClick={handleCopy} disabled={!hasText}>
                {copied ? <Check size={13} /> : <Copy size={13} />} {copied ? 'Copied' : 'Copy output'}
              </button>
              <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadTextFile(`tokenflux-optimised-${mode}.txt`, result.optimisedText)} disabled={!hasText}>
                <Download size={13} /> .txt
              </button>
              <button
                type="button"
                className="btn btn-secondary btn-sm"
                onClick={() =>
                  downloadTextFile(
                    `tokenflux-prompt-analysis-${mode}.md`,
                    buildAnalysisReport(result, tokensReady ? { original: tokens.original as number, optimised: tokens.optimised as number } : null, encoding),
                    'text/markdown;charset=utf-8',
                  )
                }
                disabled={!hasText}
              >
                <FileText size={13} /> Analysis log
              </button>
            </>
          }
        >
          {!hasText ? (
            <div className="flex min-h-[320px] flex-col items-center justify-center gap-2 rounded-lg border border-dashed border-borderstrong bg-panel2/50 p-6 text-center">
              <Info size={20} className="text-faint" />
              <p className="text-[13px] font-medium text-text">Paste a prompt or load an example to begin</p>
              <p className="max-w-md text-[12px] leading-relaxed text-muted">
                The optimised prompt appears here beside your original with removed lines struck-through and added lines highlighted, alongside real tokenizer
                counts and a structural preservation checklist.
              </p>
              <button type="button" className="btn btn-primary btn-sm mt-1" onClick={() => loadExample(EXAMPLES[0]!.text)}>
                <Sparkles size={13} /> Load enterprise example
              </button>
            </div>
          ) : (
            <>
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2 text-[11px] text-faint">
                <div className="flex flex-wrap items-center gap-2">
                  <span className="inline-flex items-center gap-1 rounded border border-bad/40 bg-bad/10 px-1.5 py-0.5 text-bad">
                    <span className="mono">− removed</span>
                  </span>
                  <span className="inline-flex items-center gap-1 rounded border border-good/40 bg-good/10 px-1.5 py-0.5 text-good">
                    <span className="mono">+ added</span>
                  </span>
                  <span>no marker = unchanged</span>
                </div>
                <label className="flex cursor-pointer items-center gap-1.5 text-muted">
                  <input
                    type="checkbox"
                    className="accent-[var(--accent)]"
                    checked={showRemovedContext}
                    onChange={(e) => setShowRemovedContext(e.target.checked)}
                  />
                  Show removed lines struck-through
                </label>
              </div>
              <div
                className="max-h-[340px] min-h-[320px] overflow-auto rounded-lg border border-border bg-bg-soft py-1"
                role="region"
                aria-label="Optimised prompt with highlighted differences"
                tabIndex={0}
              >
                {optimisedRows.length === 0 ? (
                  <div className="p-4 text-[12.5px] text-muted">
                    {showRemovedContext ? 'No differences: the text is already clean under these options.' : 'All original lines were removed under these options.'}
                  </div>
                ) : (
                  optimisedRows.map((line, i) => (
                    <div
                      key={i}
                      className={`flex gap-2 border-b border-border/30 px-3 py-0.5 font-mono text-[11.5px] leading-relaxed break-words whitespace-pre-wrap last:border-b-0 ${
                        line.type === 'removed'
                          ? 'bg-bad/10 text-bad line-through decoration-bad/60'
                          : line.type === 'added'
                            ? 'bg-good/10 text-good'
                            : 'text-text'
                      }`}
                    >
                      <span className="w-8 shrink-0 text-right text-[10.5px] text-faint no-underline select-none">{line.newLine ?? line.oldLine ?? ''}</span>
                      <span className="w-3 shrink-0 text-center font-semibold no-underline select-none">
                        {line.type === 'removed' ? '−' : line.type === 'added' ? '+' : ' '}
                      </span>
                      <span className={`min-w-0 flex-1 ${line.text === '' ? 'opacity-40' : ''}`}>{line.text || ' '}</span>
                    </div>
                  ))
                )}
              </div>
              <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
                {completeDiff.length > visibleDiff.length
                  ? `Showing the first ${visibleDiff.length} of ${completeDiff.length} diff rows; download the optimised text for the complete output. `
                  : ''}
                No instruction is silently dropped: every removal is listed below with its line and reason, and structural checks must pass for protected
                content.
              </p>
            </>
          )}
        </Panel>
      </div>

      {tokens.error ? (
        <div className="mt-4">
          <Alert tone="error" title="Tokenizer unavailable">
            {tokens.error} Token counts and cost estimates are withheld rather than guessed.
          </Alert>
        </div>
      ) : null}

      <div className="mt-4 grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
        <Kpi
          label="Original tokens"
          value={tokens.loading ? 'Counting…' : tokens.original !== null ? tokens.original.toLocaleString('en-US') : '—'}
          sub={`Encoding: ${encoding}`}
          provenance="measured"
        />
        <Kpi
          label="Optimised tokens"
          value={tokens.loading ? 'Counting…' : tokens.optimised !== null ? tokens.optimised.toLocaleString('en-US') : '—'}
          sub={hasText ? 'Counted from the transformed text' : 'Waiting for prompt text'}
          provenance="measured"
        />
        <Kpi
          label="Tokens saved"
          value={tokensSaved !== null ? tokensSaved.toLocaleString('en-US') : '—'}
          sub={lengthened ? 'Extra tokens increase input cost' : 'Original minus optimised count'}
          provenance="measured"
          tone={tokensReady && (tokens.original as number) > (tokens.optimised as number) ? 'good' : 'default'}
        />
        <Kpi
          label="Token reduction"
          value={savings && savings.reductionFraction !== null ? `${(savings.reductionFraction * 100).toFixed(1)}%` : 'N/A'}
          sub={hasText ? 'Saved ÷ original tokens · N/A when original is zero' : 'Undefined without prompt text'}
          provenance="measured"
        />
        <Kpi
          label="Est. input cost saving"
          value={savings ? `${config.workload.currency} ${savings.estimatedInputSavings.toFixed(6)}` : '—'}
          sub={savings ? `${config.workload.currency} ${pricing.inputPricePerMillion}/M input tokens (illustrative)` : 'Uses your illustrative input price'}
          provenance="estimated"
          tone={savings && savings.estimatedInputSavings > 0 ? 'good' : 'default'}
        />
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-5">
        <Panel
          className="xl:col-span-3"
          title="Optimisation controls"
          subtitle="Pick a starting mode, then fine-tune every operation. All transformations are pure functions of the input and options, so the original text is never overwritten."
        >
          <div className="flex flex-wrap items-center gap-3">
            <Segmented<OptimisationMode>
              ariaLabel="Optimisation mode"
              value={mode}
              onChange={changeMode}
              options={[
                { value: 'conservative', label: 'Conservative' },
                { value: 'balanced', label: 'Balanced' },
                { value: 'aggressive', label: 'Aggressive' },
              ]}
            />
            <button type="button" className="btn btn-ghost btn-sm" onClick={() => setOptions(defaultOptionsForMode(mode))}>
              Reset to mode defaults
            </button>
          </div>
          <p className="mt-2 rounded-lg border border-border bg-panel2 px-3 py-2 text-[12px] leading-relaxed text-muted">{MODE_DESCRIPTIONS[mode]}</p>

          <div className="mt-3 grid gap-x-5 gap-y-3 sm:grid-cols-2">
            <Toggle label="Trim trailing whitespace" hint="Never applied inside protected blocks." checked={options.trimTrailingWhitespace} onChange={(v) => updateOption('trimTrailingWhitespace', v)} />
            <Toggle label="Collapse blank-line runs" checked={options.collapseBlankLines} onChange={(v) => updateOption('collapseBlankLines', v)} />
            <Toggle label="Collapse repeated in-line spaces" hint="Skips protected blocks, numbers and inline code." checked={options.collapseSpaces} onChange={(v) => updateOption('collapseSpaces', v)} />
            <Toggle label="Remove exact duplicate paragraphs" checked={options.removeDuplicateParagraphs} onChange={(v) => updateOption('removeDuplicateParagraphs', v)} />
            <Toggle label="Remove exact duplicate lines" hint="Short or constraint-bearing lines are kept." checked={options.removeDuplicateLines} onChange={(v) => updateOption('removeDuplicateLines', v)} />
            <Toggle label="Remove duplicate sentences" hint="Skips sentences with numbers, URLs, code or negation." checked={options.removeDuplicateSentences} onChange={(v) => updateOption('removeDuplicateSentences', v)} />
            <Toggle label="Remove recognised boilerplate sentences" hint="Opt-in. Never removes negations, numeric constraints or URLs." checked={options.removeBoilerplate} onChange={(v) => updateOption('removeBoilerplate', v)} />
            <Toggle label="Remove short repeated units (aggressive)" hint="Uses shorter thresholds for paragraph, line and sentence units." checked={mode === 'aggressive'} onChange={() => undefined} disabled />
          </div>

          {options.removeBoilerplate ? (
            <div className="mt-3">
              <label className="field-label" htmlFor="custom-boilerplate">
                Extra boilerplate sentence prefixes (optional, one per line)
              </label>
              <textarea
                id="custom-boilerplate"
                className="input min-h-[64px] resize-y font-mono text-[12px]"
                placeholder={'Per our internal template\nAs previously mentioned in the handbook'}
                value={phrasesText}
                onChange={(e) => setPhrasesText(e.target.value)}
              />
              <p className="field-hint">A sentence is removed only when it starts with a recognised phrase and contains no digits, URLs, code spans or negation words. Up to 20 phrases.</p>
            </div>
          ) : null}

          <Alert tone="warn" title="Semantic equivalence is not established">
            These are structural text transformations, not a semantic rewrite. Even when every structural check passes, removing repeated text can change emphasis or
            meaning. Always review the highlighted differences before using an optimised prompt in production.
          </Alert>
        </Panel>

        <Panel
          className="xl:col-span-2"
          title="Structural preservation checks"
          subtitle="Necessary conditions that candidate text still contains the protected elements of the original."
          actions={hasText ? failedChecks.length === 0 ? <Badge tone="good">All checks passed</Badge> : <Badge tone="bad">{failedChecks.length} failed</Badge> : undefined}
        >
          <ul className="flex flex-col gap-1.5">
            {result.checks.map((c) => (
              <li key={c.id} className="flex items-start gap-2 rounded-lg border border-border bg-panel2 px-2.5 py-2">
                <span className={`mt-0.5 ${c.passed ? 'text-good' : 'text-bad'}`}>{c.passed ? <Check size={14} /> : <X size={14} />}</span>
                <div className="min-w-0">
                  <div className="text-[12.5px] font-medium text-text">{c.name}</div>
                  <div className="text-[11.5px] leading-snug text-muted">{c.detail}</div>
                </div>
              </li>
            ))}
          </ul>
          <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
            Passing structure checks does not prove that meaning, tone or completeness was preserved.{' '}
            <span className="font-medium text-muted">Semantic equivalence: not established.</span>
          </p>
        </Panel>
      </div>

      <div className="mt-4 grid gap-4 xl:grid-cols-5">
        <Panel
          className="xl:col-span-2"
          title="Measured text and cost comparison"
          subtitle="Character, word and line counts are measured on the two texts; costs use your illustrative input price only."
        >
          <div className="grid gap-3">
            <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
              <div className="section-label mb-1">Text statistics (measured)</div>
              <StatRow label="Characters" value={`${result.originalText.length.toLocaleString('en-US')} → ${result.optimisedText.length.toLocaleString('en-US')}`} />
              <StatRow label="Words" value={`${countWords(result.originalText).toLocaleString('en-US')} → ${countWords(result.optimisedText).toLocaleString('en-US')}`} />
              <StatRow label="Lines (optimiser view)" value={`${result.originalLineCount} → ${result.optimisedLineCount}`} />
              <StatRow label="Whitespace edits" value={result.whitespaceEdits.toLocaleString('en-US')} />
              <StatRow label="Redundant units recorded" value={`${result.changes.length}${result.changesTruncated ? '+' : ''}`} />
            </div>
            <div className="rounded-lg border border-border bg-panel2 px-3 py-2">
              <div className="section-label mb-1">Input cost illustration</div>
              <StatRow label="Original input cost" value={savings ? `${config.workload.currency} ${savings.originalInputCost.toFixed(6)}` : '—'} />
              <StatRow label="Optimised input cost" value={savings ? `${config.workload.currency} ${savings.optimisedInputCost.toFixed(6)}` : '—'} />
              <StatRow label="Saving at stated price" value={savings ? `${config.workload.currency} ${savings.estimatedInputSavings.toFixed(6)}` : '—'} />
              <p className="mt-1.5 text-[11px] leading-snug text-faint">
                Uses {config.workload.currency} {pricing.inputPricePerMillion}/M input tokens from Settings (editable assumption). Output tokens, retries and
                quality effects are excluded. Change the price in Settings. Prompt-layer and scheduling-layer savings are never combined.
              </p>
            </div>
          </div>
        </Panel>

        <Panel
          className="xl:col-span-3"
          title="Removed redundant units and guarded operations"
          subtitle="Only exact duplicates, recognised boilerplate (opt-in) and whitespace are touched. Every removal is listed with its line and reason."
          actions={<Badge tone={result.changes.length > 0 ? 'warn' : 'neutral'}>{result.changes.length} removal{result.changes.length === 1 ? '' : 's'} recorded</Badge>}
        >
          {result.changes.length === 0 ? (
            <p className="text-[12.5px] text-muted">
              No removable redundancy detected under the current options. {hasText ? 'Clean text is returned unchanged.' : 'Load an example to see recorded changes here.'}
            </p>
          ) : (
            <ul className="flex max-h-[300px] flex-col gap-2 overflow-auto pr-1">
              {visibleChanges.map((c) => (
                <li key={c.id} className="rounded-lg border border-border bg-panel2 px-2.5 py-2">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <Badge tone="warn">{CHANGE_LABELS[c.type]}</Badge>
                    <span className="text-[11px] text-faint">line {c.line}</span>
                  </div>
                  <p className="mt-1 font-mono text-[11.5px] leading-snug break-words text-muted">
                    {c.removed.length > 180 ? `${c.removed.slice(0, 180)}…` : c.removed || '(blank line)'}
                  </p>
                  <p className="mt-1 text-[11px] leading-snug text-faint">{c.reason}</p>
                </li>
              ))}
            </ul>
          )}
          {result.changes.length > visibleChanges.length ? (
            <p className="mt-2 text-[11.5px] text-faint">Showing {visibleChanges.length} of {result.changes.length} recorded changes.</p>
          ) : null}
          {result.skippedOperations.length > 0 ? (
            <div className="mt-3">
              <div className="section-label mb-1">Guarded / skipped operations</div>
              <ul className="list-disc space-y-1 pl-4 text-[11.5px] leading-snug text-muted">
                {result.skippedOperations.slice(0, 8).map((s, i) => (
                  <li key={i}>{s}</li>
                ))}
              </ul>
            </div>
          ) : null}
          <div className="mt-3">
            <Disclosure summary="What is protected and what this tool does not do">
              <ul className="list-disc space-y-1.5 pl-4">
                <li>Fenced code blocks, indented code, JSON blocks, block quotes and Markdown tables are copied through untouched.</li>
                <li>Lines with negation (<span className="mono">do not</span>, <span className="mono">must not</span>, <span className="mono">never</span>, …) are never removed or merged.</li>
                <li>Numbers, URLs, email addresses and inline code are not deleted; text containing them is skipped by deduplication and boilerplate removal.</li>
                <li>No paraphrasing, no summarising, no model calls and no token rewriting — only deterministic text clean-up.</li>
                <li>No guarantee of lower model cost: actual billing depends on your provider, output length and caching.</li>
                <li>No silent removal of instructions: every removed unit is recorded above and structural checks flag protected-content loss.</li>
              </ul>
              {result.notes.length > 0 ? (
                <div className="mt-2">
                  <div className="section-label mb-1">Engine notes for this run</div>
                  <ul className="list-disc space-y-1 pl-4">
                    {result.notes.map((n, i) => (
                      <li key={i}>{n}</li>
                    ))}
                  </ul>
                </div>
              ) : null}
            </Disclosure>
          </div>
        </Panel>
      </div>
    </div>
  );
}
