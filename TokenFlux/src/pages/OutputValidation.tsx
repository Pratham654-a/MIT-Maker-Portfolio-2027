import { useMemo, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle2,
  ClipboardCheck,
  Code2,
  Download,
  Plus,
  RotateCcw,
  ShieldCheck,
  Trash2,
  XCircle,
} from 'lucide-react';
import {
  cloneRules,
  describeRule,
  RULE_TYPE_LABELS,
  VALIDATION_DISCLAIMER,
  VALIDATION_PRESETS,
  validateJsonText,
  validatePatternSafety,
  validationPresetById,
  validationReportToJson,
  validationReportToText,
  validationRuleResultsToCsv,
  type ComparisonOperator,
  type ComputedOperand,
  type DateFormatId,
  type FieldValueType,
  type ValidationReport,
  type ValidationRule,
  type ValidationRuleType,
} from '../engine/validation';
import { Badge, PageHeader, Panel, SelectField, StatRow } from '../components/ui';
import { downloadTextFile } from '../lib/download';
import { CheckboxField } from '../components/CheckboxField';

const RULE_TYPE_OPTIONS: { value: ValidationRuleType; label: string }[] = (
  Object.keys(RULE_TYPE_LABELS) as ValidationRuleType[]
).map((t) => ({ value: t, label: RULE_TYPE_LABELS[t] }));

const VALUE_TYPES: FieldValueType[] = ['string', 'number', 'integer', 'boolean', 'array', 'object', 'date', 'any'];
const DATE_FORMATS: DateFormatId[] = ['YYYY-MM-DD', 'YYYY-MM', 'YYYY-MM-DDTHH:mm:ssZ'];

interface DraftRule {
  type: ValidationRuleType;
  path: string;
  valueType: FieldValueType;
  min: string;
  max: string;
  allowedValues: string;
  keywords: string;
  pattern: string;
  dateFormat: DateFormatId;
  caseSensitive: boolean;
  label: string;
  operation: 'sum' | 'product';
  operands: string;
  targetPath: string;
  tolerance: string;
  relativeTolerance: string;
  comparePath: string;
  operator: ComparisonOperator;
  compareValue: string;
  allowEqual: boolean;
  sourceText: string;
  sourcePath: string;
}

const EMPTY_DRAFT: DraftRule = {
  type: 'required-field',
  path: '',
  valueType: 'string',
  min: '',
  max: '',
  allowedValues: '',
  keywords: '',
  pattern: '',
  dateFormat: 'YYYY-MM-DD',
  caseSensitive: false,
  label: '',
  operation: 'sum',
  operands: '',
  targetPath: '',
  tolerance: '',
  relativeTolerance: '',
  comparePath: '',
  operator: 'equals',
  compareValue: '',
  allowEqual: true,
  sourceText: '',
  sourcePath: '',
};

const COMPARISON_OPERATORS: ComparisonOperator[] = [
  'equals',
  'not-equals',
  'less-than',
  'less-than-or-equal',
  'greater-than',
  'greater-than-or-equal',
];

function parseOperandList(text: string): ComputedOperand[] {
  return text
    .split(/[\n,;]+/)
    .map((s) => s.trim())
    .filter(Boolean)
    .map((entry) => {
      let sign: 1 | -1 = 1;
      let rest = entry;
      if (rest.startsWith('-')) {
        sign = -1;
        rest = rest.slice(1).trim();
      } else if (rest.startsWith('+')) {
        rest = rest.slice(1).trim();
      }
      let factor: number | undefined;
      const at = rest.lastIndexOf('@');
      if (at > 0) {
        const raw = rest.slice(at + 1).trim();
        const n = Number(raw);
        if (raw !== '' && Number.isFinite(n)) {
          factor = n;
          rest = rest.slice(0, at).trim();
        }
      }
      return factor === undefined && sign === 1 ? { path: rest } : { path: rest, ...(factor === undefined ? {} : { factor }), ...(sign === -1 ? { sign } : {}) };
    });
}

function parseCompareLiteral(raw: string): string | number | boolean {
  const trimmed = raw.trim();
  if (trimmed === '') return '';
  if (trimmed === 'true') return true;
  if (trimmed === 'false') return false;
  if (/^-?\d+(?:\.\d+)?$/.test(trimmed)) {
    const n = Number(trimmed);
    if (Number.isFinite(n)) return n;
  }
  if (trimmed.startsWith('"') && trimmed.endsWith('"')) {
    try {
      const parsed = JSON.parse(trimmed) as unknown;
      if (typeof parsed === 'string') return parsed;
    } catch {
      // fall through to raw text
    }
  }
  return trimmed;
}

let customRuleCounter = 0;

export default function OutputValidation() {
  const [presetId, setPresetId] = useState<string>(VALIDATION_PRESETS[0]!.id);
  const preset = validationPresetById(presetId) ?? VALIDATION_PRESETS[0]!;
  const [text, setText] = useState(preset.exampleValid);
  const [rules, setRules] = useState<ValidationRule[]>(() => cloneRules(preset.rules));
  const [selectedForRules, setSelectedForRules] = useState<string>(preset.id);
  const [draft, setDraft] = useState<DraftRule>(EMPTY_DRAFT);
  const [draftError, setDraftError] = useState<string | null>(null);
  const [includeDocument, setIncludeDocument] = useState(false);
  const [simulateSide, setSimulateSide] = useState<'valid' | 'invalid'>('valid');

  const applyPreset = (id: string, side?: 'valid' | 'invalid') => {
    const p = validationPresetById(id);
    if (!p) return;
    setPresetId(id);
    setSelectedForRules(id);
    setRules(cloneRules(p.rules));
    setText(side === 'invalid' ? p.exampleInvalid : p.exampleValid);
    setSimulateSide(side ?? 'valid');
    setDraftError(null);
  };

  const report: ValidationReport = useMemo(() => validateJsonText(text, rules), [text, rules]);
  const validExampleReport = useMemo(() => validateJsonText(preset.exampleValid, rules), [preset.exampleValid, rules]);
  const invalidExampleReport = useMemo(() => validateJsonText(preset.exampleInvalid, rules), [preset.exampleInvalid, rules]);

  const activePreset = validationPresetById(selectedForRules);

  const addRule = () => {
    if (rules.length >= 60) {
      setDraftError('The rule limit of 60 is reached. Remove a rule before adding another.');
      return;
    }
    const isKeyword = draft.type === 'required-keyword' || draft.type === 'forbidden-keyword';
    const needsPath = !isKeyword;
    if (needsPath && draft.path.trim() === '') {
      setDraftError('This rule type needs a field path (dot notation, optional [*] or [n] indexing).');
      return;
    }
    if (draft.pattern.trim() !== '') {
      const safety = validatePatternSafety(draft.pattern);
      if (safety) {
        setDraftError(safety);
        return;
      }
    }
    const rule: ValidationRule = {
      id: `custom-${++customRuleCounter}`,
      type: draft.type,
      path: draft.path.trim() || undefined,
      label: draft.label.trim() || undefined,
    };
    if (draft.type === 'field-type') rule.valueType = draft.valueType;
    if (draft.type === 'numeric-range' || draft.type === 'length-range' || draft.type === 'array-length') {
      if (draft.min.trim() !== '') {
        const n = Number(draft.min);
        if (!Number.isFinite(n)) {
          setDraftError('Minimum must be a finite number.');
          return;
        }
        rule.min = n;
      }
      if (draft.max.trim() !== '') {
        const n = Number(draft.max);
        if (!Number.isFinite(n)) {
          setDraftError('Maximum must be a finite number.');
          return;
        }
        rule.max = n;
      }
      if (rule.min !== undefined && rule.max !== undefined && rule.min > rule.max) {
        setDraftError('Minimum cannot be greater than maximum.');
        return;
      }
    }
    if (draft.type === 'allowed-values') {
      const vals = draft.allowedValues
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean);
      if (vals.length === 0) {
        setDraftError('Provide at least one allowed value (comma separated).');
        return;
      }
      rule.allowedValues = vals.slice(0, 100);
    }
    if (isKeyword) {
      const kws = draft.keywords
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean);
      if (kws.length === 0) {
        setDraftError('Provide at least one keyword (comma separated).');
        return;
      }
      rule.keywords = kws.slice(0, 50);
      rule.caseSensitive = draft.caseSensitive;
    }
    if (draft.type === 'pattern') {
      if (draft.pattern.trim() === '') {
        setDraftError('Pattern rules need a regular expression source.');
        return;
      }
      rule.pattern = draft.pattern.trim();
    }
    if (draft.type === 'date-format') rule.dateFormat = draft.dateFormat;
    if (draft.type === 'field-type') rule.valueType = draft.valueType;

    if (draft.type === 'computed-field') {
      const operands = parseOperandList(draft.operands);
      if (operands.length === 0 || operands.some((o) => !o.path)) {
        setDraftError('Computed-field rules need at least one operand path (comma or newline separated).');
        return;
      }
      rule.operation = draft.operation;
      rule.operands = operands.slice(0, 50);
      if (draft.targetPath.trim() !== '') rule.targetPath = draft.targetPath.trim();
      if (draft.tolerance.trim() !== '' || draft.relativeTolerance.trim() !== '') {
        const abs = draft.tolerance.trim() === '' ? 1e-6 : Number(draft.tolerance);
        const rel = draft.relativeTolerance.trim() === '' ? 0 : Number(draft.relativeTolerance);
        if (!Number.isFinite(abs) || abs < 0 || !Number.isFinite(rel) || rel < 0) {
          setDraftError('Tolerances must be non-negative finite numbers.');
          return;
        }
        rule.tolerance = abs;
        if (rel > 0) rule.relativeTolerance = rel;
      }
    }
    if (draft.type === 'field-comparison') {
      const hasPath = draft.comparePath.trim() !== '';
      const hasLiteral = draft.compareValue.trim() !== '';
      if (!hasPath && !hasLiteral) {
        setDraftError('Field comparisons need a compare path or a compare value.');
        return;
      }
      if (hasPath && hasLiteral) {
        setDraftError('Use either a compare path or a compare value, not both.');
        return;
      }
      rule.operator = draft.operator;
      if (hasPath) rule.comparePath = draft.comparePath.trim();
      else rule.compareValue = parseCompareLiteral(draft.compareValue);
      if (draft.tolerance.trim() !== '' || draft.relativeTolerance.trim() !== '') {
        const abs = draft.tolerance.trim() === '' ? 1e-6 : Number(draft.tolerance);
        const rel = draft.relativeTolerance.trim() === '' ? 0 : Number(draft.relativeTolerance);
        if (!Number.isFinite(abs) || abs < 0 || !Number.isFinite(rel) || rel < 0) {
          setDraftError('Tolerances must be non-negative finite numbers.');
          return;
        }
        rule.tolerance = abs;
        if (rel > 0) rule.relativeTolerance = rel;
      }
    }
    if (draft.type === 'date-order') {
      if (draft.targetPath.trim() === '') {
        setDraftError('Date-order rules need a target path for the later date.');
        return;
      }
      rule.targetPath = draft.targetPath.trim();
      rule.allowEqual = draft.allowEqual;
    }
    if (draft.type === 'source-match') {
      if (draft.sourceText.trim() === '' && draft.sourcePath.trim() === '') {
        setDraftError('Source-match rules need inline source text or a source path.');
        return;
      }
      if (draft.sourceText.trim() !== '') rule.sourceText = draft.sourceText;
      if (draft.sourcePath.trim() !== '') rule.sourcePath = draft.sourcePath.trim();
    }

    setRules((prev) => [...prev, rule]);
    setDraft(EMPTY_DRAFT);
    setDraftError(null);
  };

  const removeRule = (id: string) => setRules((prev) => prev.filter((r) => r.id !== id));
  const toggleRule = (id: string) =>
    setRules((prev) => prev.map((r) => (r.id === id ? { ...r, enabled: r.enabled === false } : r)));

  const exportJson = () => {
    const content = validationReportToJson(report, { includeDocument });
    downloadTextFile('tokenflux-output-validation-report.json', content, 'application/json;charset=utf-8');
  };
  const exportText = () => {
    const content = validationReportToText(report, { includeDocument });
    downloadTextFile('tokenflux-output-validation-report.txt', content, 'text/plain;charset=utf-8');
  };

  const statusTone =
    report.reviewStatus === 'structurally-valid'
      ? 'border-good/40 bg-good/10 text-good'
      : report.reviewStatus === 'structurally-invalid' || report.reviewStatus === 'invalid-json'
        ? 'border-bad/40 bg-bad/10 text-bad'
        : 'border-borderstrong bg-panel2 text-muted';

  const statusLabel: Record<ValidationReport['reviewStatus'], string> = {
    'structurally-valid': 'Structurally valid — passed all enabled structural rules',
    'structurally-invalid': 'Structurally invalid — one or more rules failed',
    'invalid-json': 'Invalid JSON — could not be parsed',
    'not-run': 'No applicable rules were evaluated',
  };

  const s = report.summary;
  const overLimit = text.length > report.limits.maxInputChars;

  return (
    <div className="fade-in">
      <PageHeader
        title="Output Validation"
        badge={<Badge tone="cyan">Local · deterministic</Badge>}
        description="Validate pasted JSON output against declarative structural rules: JSON validity, required fields, types, numeric ranges, allowed values, duplicates, lengths, keywords, dates, computed-field arithmetic, cross-field comparisons, date ordering and source traceability. Nothing is sent over the network, nothing is stored, and no code is evaluated."
      />

      <div className="mb-4 flex items-start gap-2.5 rounded-xl border border-warn/40 bg-warn/10 px-4 py-3 text-[12.5px] leading-relaxed text-text" role="note">
        <AlertTriangle size={16} className="mt-0.5 shrink-0 text-warn" />
        <div>
          <span className="font-semibold">{VALIDATION_DISCLAIMER}</span>
          <div className="mt-0.5 text-[11.5px] text-muted">
            This page checks structure only: it can show that fields are present, correctly typed and within bounds. It cannot tell whether an extracted value is
            true, whether a summary is faithful to a source document, or whether an output is hallucinated.
          </div>
        </div>
      </div>

      <div className="grid gap-4 xl:grid-cols-[minmax(0,1.05fr)_minmax(0,1fr)]">
        {/* ------------------------------- Input side ------------------------------- */}
        <div className="flex flex-col gap-4">
          <Panel
            title="Example dataset and JSON input"
            subtitle="Pick an example dataset or paste your own JSON. Input stays in this tab’s memory and is not persisted or transmitted."
            actions={
              <div className="flex flex-wrap gap-1.5">
                <button type="button" className="btn btn-secondary btn-sm" onClick={() => applyPreset(presetId, 'valid')}>
                  <RotateCcw size={12} /> Valid example
                </button>
                <button type="button" className="btn btn-secondary btn-sm" onClick={() => applyPreset(presetId, 'invalid')}>
                  Invalid example
                </button>
              </div>
            }
          >
            <div className="grid gap-3 sm:grid-cols-2">
              <SelectField
                label="Example dataset"
                value={selectedForRules}
                onChange={(v) => applyPreset(v)}
                options={VALIDATION_PRESETS.map((p) => ({ value: p.id, label: p.name }))}
              />
              <div>
                <div className="field-label">Dataset description</div>
                <p className="text-[12px] leading-snug text-muted">{preset.description}</p>
              </div>
            </div>
            <div className="mt-3 flex flex-wrap items-center justify-between gap-2">
              <label htmlFor="validation-json-input" className="field-label !mb-0">
                JSON text
              </label>
              <span className={`tabular text-[11.5px] ${overLimit ? 'font-medium text-bad' : 'text-faint'}`}>
                {text.length.toLocaleString('en-US')} / {report.limits.maxInputChars.toLocaleString('en-US')} characters
              </span>
            </div>
            <textarea
              id="validation-json-input"
              className="input mono mt-1 min-h-[260px] resize-y text-[12px] leading-relaxed"
              spellCheck={false}
              value={text}
              onChange={(e) => setText(e.target.value)}
              aria-describedby="validation-input-hint"
              placeholder='{ "field": "value" }'
            />
            <p id="validation-input-hint" className="field-hint">
              Limits: {report.limits.maxInputChars.toLocaleString('en-US')} characters · {report.limits.maxDepth} nesting levels ·{' '}
              {report.limits.maxNodes.toLocaleString('en-US')} values · {report.limits.maxRules} rules. Inputs beyond a limit are refused with an explanation rather
              than partially validated.
            </p>
          </Panel>

          <Panel
            title="Rules and user-defined criteria"
            subtitle={`${rules.length} rule(s) loaded from "${activePreset?.name ?? 'Custom'}". Disable a rule to exclude it, remove it, or add your own structural criterion below.`}
          >
            <div className="overflow-x-auto rounded-lg border border-border">
              <table className="w-full min-w-[520px] border-collapse text-left">
                <thead>
                  <tr>
                    <th className="th">Rule</th>
                    <th className="th">Path</th>
                    <th className="th text-right">Status</th>
                    <th className="th text-right">Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {rules.map((r) => {
                    const result = report.ruleResults.find((x) => x.ruleId === r.id);
                    return (
                      <tr key={r.id} className={r.enabled === false ? 'opacity-55' : undefined}>
                        <td className="td">
                          <div className="text-[12px] font-medium text-text">{r.label || describeRule(r)}</div>
                          <div className="text-[10.5px] text-faint">
                            {RULE_TYPE_LABELS[r.type]} · {r.id}
                          </div>
                        </td>
                        <td className="td mono text-[11px]">
                          {r.type === 'date-order'
                            ? `${r.path ?? ''} ${r.allowEqual === false ? '<' : '≤'} ${r.targetPath ?? ''}`
                            : r.type === 'field-comparison'
                              ? `${r.path ?? ''} ${r.operator ?? 'equals'} ${r.comparePath ?? String(r.compareValue ?? '')}`
                              : r.path ?? '(all strings)'}
                        </td>
                        <td className="td text-right">
                          {r.enabled === false ? (
                            <Badge>Disabled</Badge>
                          ) : result?.skipped ? (
                            <Badge tone="neutral">Skipped</Badge>
                          ) : result?.passed ? (
                            <Badge tone="good">Passed</Badge>
                          ) : (
                            <Badge tone="bad">Failed</Badge>
                          )}
                        </td>
                        <td className="td text-right">
                          <div className="inline-flex gap-1">
                            <button type="button" className="btn btn-ghost btn-sm" onClick={() => toggleRule(r.id)}>
                              {r.enabled === false ? 'Enable' : 'Disable'}
                            </button>
                            <button
                              type="button"
                              className="btn btn-ghost btn-sm !px-1.5 text-bad"
                              onClick={() => removeRule(r.id)}
                              aria-label={`Remove rule ${r.label || r.id}`}
                              title="Remove rule"
                            >
                              <Trash2 size={13} />
                            </button>
                          </div>
                        </td>
                      </tr>
                    );
                  })}
                  {rules.length === 0 ? (
                    <tr>
                      <td colSpan={4} className="td py-4 text-center text-muted">
                        No rules enabled. Choose a preset or add a criterion.
                      </td>
                    </tr>
                  ) : null}
                </tbody>
              </table>
            </div>

            <div className="mt-4 rounded-lg border border-border bg-panel2 p-3">
              <div className="section-label mb-2">Add a structural criterion</div>
              <div className="grid gap-2.5 sm:grid-cols-2 lg:grid-cols-3">
                <SelectField
                  label="Rule type"
                  value={draft.type}
                  onChange={(v) => setDraft((d) => ({ ...d, type: v as ValidationRuleType }))}
                  options={RULE_TYPE_OPTIONS}
                />
                <div className="min-w-0">
                  <label className="field-label" htmlFor="custom-rule-path">
                    {draft.type === 'computed-field'
                      ? 'Target field path (the computed result)'
                      : draft.type === 'date-order'
                        ? 'Earlier date path'
                        : draft.type === 'source-match'
                          ? 'Target path to trace against the source'
                          : draft.type === 'field-comparison'
                            ? 'Left-hand field path'
                            : draft.type === 'required-keyword' || draft.type === 'forbidden-keyword'
                              ? 'Field path (optional)'
                              : 'Field path'}
                  </label>
                  <input
                    id="custom-rule-path"
                    className="input mono"
                    value={draft.path}
                    onChange={(e) => setDraft((d) => ({ ...d, path: e.target.value }))}
                    placeholder="lineItems[*].amount"
                  />
                </div>
                {draft.type === 'field-type' ? (
                  <SelectField
                    label="Expected type"
                    value={draft.valueType}
                    onChange={(v) => setDraft((d) => ({ ...d, valueType: v as FieldValueType }))}
                    options={VALUE_TYPES.map((v) => ({ value: v, label: v }))}
                  />
                ) : null}
                {draft.type === 'date-format' ? (
                  <SelectField
                    label="Date format"
                    value={draft.dateFormat}
                    onChange={(v) => setDraft((d) => ({ ...d, dateFormat: v as DateFormatId }))}
                    options={DATE_FORMATS.map((f) => ({ value: f, label: f }))}
                  />
                ) : null}
                {draft.type === 'numeric-range' || draft.type === 'length-range' || draft.type === 'array-length' ? (
                  <>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-min">
                        Minimum
                      </label>
                      <input id="custom-rule-min" type="number" className="input" value={draft.min} onChange={(e) => setDraft((d) => ({ ...d, min: e.target.value }))} placeholder="optional" />
                    </div>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-max">
                        Maximum
                      </label>
                      <input id="custom-rule-max" type="number" className="input" value={draft.max} onChange={(e) => setDraft((d) => ({ ...d, max: e.target.value }))} placeholder="optional" />
                    </div>
                  </>
                ) : null}
                {draft.type === 'allowed-values' ? (
                  <div className="min-w-0 sm:col-span-2">
                    <label className="field-label" htmlFor="custom-rule-allowed">
                      Allowed values (comma separated)
                    </label>
                    <input id="custom-rule-allowed" className="input" value={draft.allowedValues} onChange={(e) => setDraft((d) => ({ ...d, allowedValues: e.target.value }))} placeholder="USD, EUR, GBP" />
                  </div>
                ) : null}
                {draft.type === 'required-keyword' || draft.type === 'forbidden-keyword' ? (
                  <>
                    <div className="min-w-0 sm:col-span-2">
                      <label className="field-label" htmlFor="custom-rule-keywords">
                        Keywords (comma separated)
                      </label>
                      <input id="custom-rule-keywords" className="input" value={draft.keywords} onChange={(e) => setDraft((d) => ({ ...d, keywords: e.target.value }))} placeholder="recommend, conclusion" />
                    </div>
                    <div className="flex items-end pb-1.5">
                      <CheckboxField label="Case sensitive" checked={draft.caseSensitive} onChange={(v) => setDraft((d) => ({ ...d, caseSensitive: v }))} />
                    </div>
                  </>
                ) : null}
                {draft.type === 'pattern' ? (
                  <div className="min-w-0 sm:col-span-2">
                    <label className="field-label" htmlFor="custom-rule-pattern">
                      Pattern (JavaScript regex source, evaluated locally — never executable code)
                    </label>
                    <input id="custom-rule-pattern" className="input mono" value={draft.pattern} onChange={(e) => setDraft((d) => ({ ...d, pattern: e.target.value }))} placeholder="^INV-[0-9]{4}-[0-9]{3}$" />
                    <p className="field-hint">Nested quantifiers and backreferences are rejected to prevent pathological regular expressions; max 120 characters.</p>
                  </div>
                ) : null}
                {draft.type === 'computed-field' ? (
                  <>
                    <SelectField
                      label="Operation"
                      value={draft.operation}
                      onChange={(v) => setDraft((d) => ({ ...d, operation: v as 'sum' | 'product' }))}
                      options={[
                        { value: 'sum', label: 'Sum of operands' },
                        { value: 'product', label: 'Product of operands' },
                      ]}
                    />
                    <div className="min-w-0 sm:col-span-2">
                      <label className="field-label" htmlFor="custom-rule-operands">
                        Operands (comma or newline separated paths; optional leading - and @factor)
                      </label>
                      <textarea
                        id="custom-rule-operands"
                        className="input mono min-h-[60px]"
                        value={draft.operands}
                        onChange={(e) => setDraft((d) => ({ ...d, operands: e.target.value }))}
                        placeholder="lineItems[*].quantity, lineItems[*].unitPrice"
                      />
                      <p className="field-hint">Wildcards align with wildcard indices in the target path; when the target is scalar, wildcard operands are summed. No expressions are evaluated.</p>
                    </div>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-target-path">
                        Target path (optional if same as field path)
                      </label>
                      <input id="custom-rule-target-path" className="input mono" value={draft.targetPath} onChange={(e) => setDraft((d) => ({ ...d, targetPath: e.target.value }))} placeholder="totalAmount" />
                    </div>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-tolerance">
                        Absolute tolerance
                      </label>
                      <input id="custom-rule-tolerance" type="number" className="input" value={draft.tolerance} onChange={(e) => setDraft((d) => ({ ...d, tolerance: e.target.value }))} placeholder="0.000001" />
                    </div>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-rel-tolerance">
                        Relative tolerance
                      </label>
                      <input id="custom-rule-rel-tolerance" type="number" className="input" value={draft.relativeTolerance} onChange={(e) => setDraft((d) => ({ ...d, relativeTolerance: e.target.value }))} placeholder="0" />
                    </div>
                  </>
                ) : null}
                {draft.type === 'field-comparison' ? (
                  <>
                    <SelectField
                      label="Operator"
                      value={draft.operator}
                      onChange={(v) => setDraft((d) => ({ ...d, operator: v as ComparisonOperator }))}
                      options={COMPARISON_OPERATORS.map((op) => ({ value: op, label: op }))}
                    />
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-compare-path">
                        Compare path (optional)
                      </label>
                      <input id="custom-rule-compare-path" className="input mono" value={draft.comparePath} onChange={(e) => setDraft((d) => ({ ...d, comparePath: e.target.value }))} placeholder="totalAmount" />
                    </div>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-compare-value">
                        Compare value (optional)
                      </label>
                      <input id="custom-rule-compare-value" className="input mono" value={draft.compareValue} onChange={(e) => setDraft((d) => ({ ...d, compareValue: e.target.value }))} placeholder="0 or paid" />
                    </div>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-cmp-tolerance">
                        Absolute tolerance (numbers)
                      </label>
                      <input id="custom-rule-cmp-tolerance" type="number" className="input" value={draft.tolerance} onChange={(e) => setDraft((d) => ({ ...d, tolerance: e.target.value }))} placeholder="0.000001" />
                    </div>
                    <p className="field-hint sm:col-span-2">Use either a compare path or a compare value. Values are never coerced across data types; strings match case-insensitively unless case sensitivity is enabled in a rule.</p>
                  </>
                ) : null}
                {draft.type === 'date-order' ? (
                  <>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-date-target">
                        Later date path
                      </label>
                      <input id="custom-rule-date-target" className="input mono" value={draft.targetPath} onChange={(e) => setDraft((d) => ({ ...d, targetPath: e.target.value }))} placeholder="dueDate" />
                    </div>
                    <div className="flex items-end pb-1.5">
                      <CheckboxField label="Allow equal dates" checked={draft.allowEqual} onChange={(v) => setDraft((d) => ({ ...d, allowEqual: v }))} />
                    </div>
                    <p className="field-hint sm:col-span-2">Both dates must use a supported ISO form: YYYY-MM-DD, YYYY-MM or YYYY-MM-DDTHH:mm:ssZ. Invalid calendar dates fail.</p>
                  </>
                ) : null}
                {draft.type === 'source-match' ? (
                  <>
                    <div className="min-w-0">
                      <label className="field-label" htmlFor="custom-rule-source-path">
                        Source field path (optional)
                      </label>
                      <input id="custom-rule-source-path" className="input mono" value={draft.sourcePath} onChange={(e) => setDraft((d) => ({ ...d, sourcePath: e.target.value }))} placeholder="sourceText" />
                    </div>
                    <div className="min-w-0 sm:col-span-2">
                      <label className="field-label" htmlFor="custom-rule-source-text">
                        Inline source text (optional)
                      </label>
                      <textarea
                        id="custom-rule-source-text"
                        className="input min-h-[60px]"
                        value={draft.sourceText}
                        onChange={(e) => setDraft((d) => ({ ...d, sourceText: e.target.value }))}
                        placeholder="Invoice INV-2026-104 from Northwind Traders, total 1240.50 USD."
                      />
                      <p className="field-hint">Checks that each scalar value at the target path appears as text (strings), as a matching number, or as a true/false token in the declared source.</p>
                    </div>
                  </>
                ) : null}
                <div className="min-w-0">
                  <label className="field-label" htmlFor="custom-rule-label">
                    Optional label
                  </label>
                  <input id="custom-rule-label" className="input" value={draft.label} onChange={(e) => setDraft((d) => ({ ...d, label: e.target.value }))} placeholder="Human-readable rule name" />
                </div>
              </div>
              {draftError ? (
                <div className="mt-2 rounded-md border border-bad/40 bg-bad/10 px-2.5 py-1.5 text-[12px] text-bad" role="alert">
                  {draftError}
                </div>
              ) : null}
              <div className="mt-2.5 flex justify-end">
                <button type="button" className="btn btn-primary btn-sm" onClick={addRule}>
                  <Plus size={13} /> Add criterion
                </button>
              </div>
            </div>
          </Panel>
        </div>

        {/* ------------------------------- Results side ------------------------------- */}
        <div className="flex flex-col gap-4">
          <Panel
            title="Validation result"
            subtitle="Computed locally from the JSON text and enabled rules above."
            actions={
              <div className="flex flex-wrap gap-1.5">
                <button type="button" className="btn btn-secondary btn-sm" onClick={exportJson}>
                  <Download size={13} /> JSON
                </button>
                <button type="button" className="btn btn-secondary btn-sm" onClick={exportText}>
                  <Download size={13} /> TXT
                </button>
                <button type="button" className="btn btn-secondary btn-sm" onClick={() => downloadTextFile('tokenflux-output-validation-rules.csv', validationRuleResultsToCsv(report), 'text/csv;charset=utf-8')}>
                  <Download size={13} /> CSV
                </button>
              </div>
            }
          >
            <div className={`flex items-start gap-2.5 rounded-lg border px-3 py-2.5 ${statusTone}`} role="status">
              {report.reviewStatus === 'structurally-valid' ? <CheckCircle2 size={17} className="mt-0.5 shrink-0" /> : <XCircle size={17} className="mt-0.5 shrink-0" />}
              <div className="min-w-0">
                <div className="text-[13px] font-semibold">{statusLabel[report.reviewStatus]}</div>
                <div className="mt-0.5 text-[11.5px] leading-snug opacity-90">
                  {report.validJson ? 'JSON parsed successfully.' : report.jsonError}
                </div>
              </div>
            </div>

            <div className="mt-3 grid grid-cols-2 gap-2 sm:grid-cols-3">
              <div className="rounded-lg border border-border bg-panel2 p-2.5">
                <div className="text-[10px] font-medium tracking-wide text-faint uppercase">Rules passed</div>
                <div className="tabular mt-0.5 text-[18px] font-semibold text-good">{s.passedRules}</div>
                <div className="text-[10.5px] text-faint">of {s.totalRules} enabled</div>
              </div>
              <div className="rounded-lg border border-border bg-panel2 p-2.5">
                <div className="text-[10px] font-medium tracking-wide text-faint uppercase">Rules failed</div>
                <div className={`tabular mt-0.5 text-[18px] font-semibold ${s.failedRules > 0 ? 'text-bad' : 'text-text'}`}>{s.failedRules}</div>
                <div className="text-[10.5px] text-faint">{s.skippedRules} skipped (no matching values)</div>
              </div>
              <div className="rounded-lg border border-border bg-panel2 p-2.5">
                <div className="text-[10px] font-medium tracking-wide text-faint uppercase">Rule pass rate</div>
                <div className="tabular mt-0.5 text-[18px] font-semibold text-text">{s.rulePassRate === null ? 'N/A' : `${(s.rulePassRate * 100).toFixed(1)}%`}</div>
                <div className="text-[10.5px] text-faint">evaluated rules only</div>
              </div>
              <div className="rounded-lg border border-border bg-panel2 p-2.5">
                <div className="text-[10px] font-medium tracking-wide text-faint uppercase">Checks passed</div>
                <div className="tabular mt-0.5 text-[18px] font-semibold text-text">
                  {s.passedChecks} / {s.totalChecks}
                </div>
                <div className="text-[10.5px] text-faint">value-level checks</div>
              </div>
              <div className="rounded-lg border border-border bg-panel2 p-2.5">
                <div className="text-[10px] font-medium tracking-wide text-faint uppercase">Check pass rate</div>
                <div className="tabular mt-0.5 text-[18px] font-semibold text-text">{s.checkPassRate === null ? 'N/A' : `${(s.checkPassRate * 100).toFixed(1)}%`}</div>
                <div className="text-[10.5px] text-faint">zero-denominator safe</div>
              </div>
              <div className="rounded-lg border border-border bg-panel2 p-2.5">
                <div className="text-[10px] font-medium tracking-wide text-faint uppercase">Failed reasons</div>
                <div className={`tabular mt-0.5 text-[18px] font-semibold ${s.failedReasons > 0 ? 'text-bad' : 'text-text'}`}>{s.failedReasons}</div>
                <div className="text-[10.5px] text-faint">shown up to 25 per rule</div>
              </div>
            </div>

            <div className="mt-3 grid gap-2 sm:grid-cols-2">
              <StatRow label="Input characters" value={report.inputChars.toLocaleString('en-US')} />
              <StatRow label="Valid JSON" value={report.validJson ? 'yes' : 'no'} />
              {report.structure ? (
                <>
                  <StatRow label="Root type" value={report.structure.rootType} />
                  <StatRow label="Values / max depth" value={`${report.structure.nodeCount.toLocaleString('en-US')} / ${report.structure.maxDepth}`} />
                </>
              ) : null}
            </div>
            {report.structure ? <p className="mt-2 text-[11px] leading-snug text-faint">{report.structure.duplicateKeyNote}</p> : null}

            <div className="mt-3 flex flex-wrap items-center gap-2">
              <CheckboxField
                label="Include raw JSON document in exports (off by default to avoid exporting sensitive text)"
                checked={includeDocument}
                onChange={setIncludeDocument}
              />
            </div>
            <p className="mt-1.5 text-[11px] leading-snug text-faint">
              Default exports contain only rule outcomes, field paths, failure messages and suggestions — never the input document. {report.redactionNote}
            </p>
          </Panel>

          <Panel title="Failed rules, reasons and suggested corrections" subtitle="Each failure names the field path, what went wrong and a concrete structural fix.">
            {report.failedRules.length === 0 ? (
              <div className="flex items-center gap-2 rounded-lg border border-good/35 bg-good/10 px-3 py-2.5 text-[12.5px] text-good">
                <ClipboardCheck size={15} /> No structural rule failures for this input.
                {report.reviewStatus === 'invalid-json' ? ' (Parsing failed before rule checks ran.)' : ''}
              </div>
            ) : (
              <div className="flex flex-col gap-2.5">
                {report.failedRules.map((r) => (
                  <div key={r.ruleId} className="rounded-lg border border-bad/30 bg-bad/5 p-3">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <span className="text-[12.5px] font-semibold text-text">{r.label}</span>
                      <Badge tone="bad">
                        {r.failed} failed / {r.checked} checked
                      </Badge>
                    </div>
                    <div className="mt-0.5 text-[11px] text-faint">
                      {RULE_TYPE_LABELS[r.type]} · target {r.target}
                    </div>
                    <ul className="mt-2 flex flex-col gap-1.5">
                      {r.reasons.map((reason, i) => (
                        <li key={i} className="rounded-md border border-border bg-panel2 px-2.5 py-1.5 text-[12px] leading-relaxed">
                          <div className="flex flex-wrap items-baseline gap-x-2">
                            <span className="mono text-[11px] text-accentstrong">{reason.path}</span>
                            <span className="text-text">{reason.message}</span>
                          </div>
                          <div className="mt-0.5 text-[11.5px] text-muted">Suggested fix: {reason.suggestion}</div>
                        </li>
                      ))}
                    </ul>
                    {r.truncated ? <p className="mt-1.5 text-[11px] text-faint">Additional failures were truncated to keep memory bounded.</p> : null}
                  </div>
                ))}
              </div>
            )}

            {report.suggestedCorrections.length > 0 ? (
              <div className="mt-3">
                <div className="section-label mb-1.5">Consolidated suggested corrections</div>
                <ul className="flex list-disc flex-col gap-1 pl-4 text-[12px] leading-relaxed text-muted">
                  {report.suggestedCorrections.map((c, i) => (
                    <li key={i}>{c}</li>
                  ))}
                </ul>
              </div>
            ) : null}
          </Panel>

          <Panel
            title="Side-by-side: valid vs invalid example"
            subtitle={`Preset "${preset.name}". Both examples are validated against the currently loaded rules (including any edits).`}
            actions={
              <div className="flex gap-1.5">
                <button type="button" className={`btn btn-sm ${simulateSide === 'valid' ? 'btn-primary' : 'btn-secondary'}`} onClick={() => setSimulateSide('valid')}>
                  Valid example
                </button>
                <button type="button" className={`btn btn-sm ${simulateSide === 'invalid' ? 'btn-primary' : 'btn-secondary'}`} onClick={() => setSimulateSide('invalid')}>
                  Invalid example
                </button>
              </div>
            }
          >
            <div className="grid gap-3 lg:grid-cols-2">
              {(
                [
                  { key: 'valid', title: 'Valid example', body: preset.exampleValid, rep: validExampleReport },
                  { key: 'invalid', title: 'Invalid example', body: preset.exampleInvalid, rep: invalidExampleReport },
                ] as const
              ).map((col) => (
                <div key={col.key} className={`rounded-lg border ${simulateSide === col.key ? 'border-accent' : 'border-border'} bg-bg-soft`}>
                  <div className="flex items-center justify-between gap-2 border-b border-border px-2.5 py-1.5">
                    <span className="text-[11.5px] font-semibold text-text">{col.title}</span>
                    <Badge tone={col.rep.reviewStatus === 'structurally-valid' ? 'good' : 'bad'}>
                      {col.rep.reviewStatus === 'structurally-valid' ? 'Passed' : col.rep.reviewStatus === 'invalid-json' ? 'Invalid JSON' : `${col.rep.summary.failedRules} rule(s) failed`}
                    </Badge>
                  </div>
                  <pre className="code-block m-0 max-h-[260px] rounded-none border-0 bg-transparent text-[11px]">{col.body}</pre>
                  <div className="border-t border-border px-2.5 py-1.5">
                    <button type="button" className="btn btn-ghost btn-sm !px-1.5 text-accentstrong" onClick={() => setText(col.body)}>
                      <Code2 size={12} /> Use this example in the input editor
                    </button>
                  </div>
                </div>
              ))}
            </div>
            <p className="mt-2 text-[11.5px] leading-relaxed text-faint">
              The invalid example is intentionally malformed (or structurally incomplete) to demonstrate each failure category: parse errors, missing fields, wrong
              types, out-of-range numbers, disallowed values, invalid dates, duplicate values, keyword violations and length limits.
            </p>
          </Panel>

          <Panel title="Rule-by-rule details" subtitle="All enabled rules, including skipped rules and their checked/failed counts.">
            <div className="overflow-x-auto">
              <table className="w-full min-w-[520px] border-collapse text-left">
                <thead>
                  <tr>
                    <th className="th">Rule</th>
                    <th className="th">Type</th>
                    <th className="th text-right">Checked</th>
                    <th className="th text-right">Failed</th>
                    <th className="th">Outcome</th>
                  </tr>
                </thead>
                <tbody>
                  {report.ruleResults.map((r) => (
                    <tr key={r.ruleId}>
                      <td className="td">{r.label}</td>
                      <td className="td text-[11.5px] text-muted">{RULE_TYPE_LABELS[r.type]}</td>
                      <td className="td tabular text-right">{r.checked}</td>
                      <td className="td tabular text-right">{r.failed}</td>
                      <td className="td">
                        {r.skipped ? (
                          <span className="text-[11.5px] text-faint" title={r.skipReason}>
                            Skipped — {r.skipReason}
                          </span>
                        ) : r.passed ? (
                          <span className="inline-flex items-center gap-1 text-[11.5px] text-good">
                            <CheckCircle2 size={12} /> Passed
                          </span>
                        ) : (
                          <span className="inline-flex items-center gap-1 text-[11.5px] text-bad">
                            <XCircle size={12} /> Failed
                          </span>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </Panel>
        </div>
      </div>

      <div className="mt-4 flex items-start gap-2.5 rounded-xl border border-border bg-panel px-4 py-3 text-[12px] leading-relaxed text-muted">
        <ShieldCheck size={15} className="mt-0.5 shrink-0 text-cyan" />
        <p>
          <span className="font-medium text-text">Privacy &amp; safety:</span> validation runs entirely in this browser tab using a bounded JSON parser, own-property
          path resolution, guarded regular expressions and no <span className="mono">eval</span>/<span className="mono">Function</span> execution. Unsafe keys such as{' '}
          <span className="mono">__proto__</span> are rejected before rule evaluation. {report.redactionNote} {VALIDATION_DISCLAIMER}
        </p>
      </div>
    </div>
  );
}
