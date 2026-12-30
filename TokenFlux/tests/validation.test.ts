import { describe, expect, it } from 'vitest';
import {
  VALIDATION_PRESETS,
  cloneRules,
  validationPassRate,
  validationPresetById,
  validationReportToJson,
  validationReportToText,
  validationRuleResultsToCsv,
  validateJsonText,
  type ValidationRule,
} from '../src/engine/validation';

describe('validation engine regression (F2/F3)', () => {
  it('valid examples of every preset pass all applicable structural rules', () => {
    for (const preset of VALIDATION_PRESETS) {
      const report = validateJsonText(preset.exampleValid, preset.rules);
      expect(report.validJson, preset.id).toBe(true);
      expect(report.reviewStatus, preset.id).toBe('structurally-valid');
      expect(report.summary.failedRules, `${preset.id} failed rules`).toBe(0);
      expect(report.failedRules, preset.id).toEqual([]);
      expect(report.summary.failedChecks, preset.id).toBe(0);
      expect(report.summary.totalChecks, `${preset.id} checks`).toBeGreaterThan(0);
    }
  });

  it('invalid examples fail the expected structural rules', () => {
    const invoice = validationPresetById('invoice-extraction')!;
    const report = validateJsonText(invoice.exampleInvalid, invoice.rules);
    expect(report.validJson).toBe(true);
    expect(report.reviewStatus).toBe('structurally-invalid');
    expect(report.summary.failedRules).toBeGreaterThan(0);
    const failedIds = report.failedRules.map((r) => r.ruleId);
    expect(failedIds).toEqual(
      expect.arrayContaining([
        'inv-number-pattern',
        'inv-date-fmt',
        'inv-vendor-name',
        'inv-currency-enum',
        'inv-total-type',
        'inv-tax-range',
        'inv-line-amount-computed',
        'inv-total-computed',
        'inv-tax-lte-total',
        'inv-due-order',
        'inv-number-source',
        'inv-vendor-source',
      ]),
    );
    const lineComputed = report.failedRules.find((r) => r.ruleId === 'inv-line-amount-computed')!;
    expect(lineComputed.reasons[0]!.path).toBe('lineItems[0].amount');
    expect(report.failedRules.some((r) => r.reasons.some((x) => x.path.startsWith('lineItems[0]')))).toBe(true);

    for (const preset of VALIDATION_PRESETS) {
      if (preset.id === 'invoice-extraction' || preset.id === 'incomplete-json') continue;
      const invalid = validateJsonText(preset.exampleInvalid, preset.rules);
      expect(invalid.reviewStatus, preset.id).toBe('structurally-invalid');
      expect(invalid.summary.failedRules, preset.id).toBeGreaterThan(0);
    }
    const incomplete = validationPresetById('incomplete-json')!;
    const invalidJson = validateJsonText(incomplete.exampleInvalid, incomplete.rules);
    expect(invalidJson.validJson).toBe(false);
    expect(invalidJson.reviewStatus).toBe('invalid-json');
    expect(invalidJson.summary.totalRules).toBe(incomplete.rules.length);
    expect(invalidJson.summary.skippedRules).toBe(incomplete.rules.length);
    expect(invalidJson.summary.passRate).toBeNull();
  });

  it('resolves nested property + wildcard and indexed paths correctly', () => {
    const doc = JSON.stringify({
      lineItems: [
        { lineId: 'L1', amount: 10, tags: ['a', 'b'] },
        { lineId: 'L2', amount: 20, tags: ['c'] },
      ],
    });
    const rules: ValidationRule[] = [
      { id: 'req', type: 'required-field', path: 'lineItems[*].lineId' },
      { id: 'indexed-type', type: 'field-type', path: 'lineItems[1].lineId', valueType: 'string' },
      { id: 'unique', type: 'unique-field', path: 'lineItems[*].lineId' },
      { id: 'amount-range', type: 'numeric-range', path: 'lineItems[*].amount', min: 0, max: 15 },
      { id: 'nested-wildcard', type: 'required-field', path: 'lineItems[*].tags[*]' },
    ];
    const report = validateJsonText(doc, rules);
    const byId = new Map(report.ruleResults.map((r) => [r.ruleId, r]));
    expect(byId.get('req')!.passed).toBe(true);
    expect(byId.get('req')!.checked).toBe(2);
    expect(byId.get('indexed-type')!.passed).toBe(true);
    expect(byId.get('indexed-type')!.checked).toBe(1);
    expect(byId.get('unique')!.passed).toBe(true);
    expect(byId.get('unique')!.checked).toBe(2);
    expect(byId.get('amount-range')!.passed).toBe(false);
    expect(byId.get('amount-range')!.reasons[0]!.path).toBe('lineItems[1].amount');
    expect(byId.get('nested-wildcard')!.checked).toBe(3);

    const missing = validateJsonText(JSON.stringify({ lineItems: [{ lineId: 'L1' }, {}] }), [
      { id: 'req', type: 'required-field', path: 'lineItems[*].lineId' },
    ]);
    expect(missing.ruleResults[0]!.failed).toBe(1);
    expect(missing.ruleResults[0]!.reasons[0]!.path).toBe('lineItems[1].lineId');
  });

  it('handles missing fields and empty arrays by skipping non-required checks and failing required ones', () => {
    const doc = JSON.stringify({ items: [] });
    const report = validateJsonText(doc, [
      { id: 'req', type: 'required-field', path: 'items[*].sku' },
      { id: 'range', type: 'numeric-range', path: 'items[*].price', min: 0 },
      { id: 'len', type: 'length-range', path: 'missing', min: 1 },
    ]);
    const byId = new Map(report.ruleResults.map((r) => [r.ruleId, r]));
    expect(byId.get('req')!.passed).toBe(false);
    expect(byId.get('range')!.skipped).toBe(true);
    expect(byId.get('range')!.checked).toBe(0);
    expect(byId.get('len')!.skipped).toBe(true);
    expect(report.summary.skippedRules).toBe(2);
    // Skipped rules do not dilute the evaluated rule pass rate.
    expect(report.summary.rulePassRate).toBe(0);
  });

  it('computes pass rates safely including zero-denominator cases', () => {
    expect(validationPassRate(0, 0)).toBeNull();
    expect(validationPassRate(3, 0)).toBeNull();
    expect(validationPassRate(0, 4)).toBe(0);
    expect(validationPassRate(3, 4)).toBeCloseTo(0.75, 12);
    const none = validateJsonText('{}', []);
    expect(none.reviewStatus).toBe('not-run');
    expect(none.summary.rulePassRate).toBeNull();
    expect(none.summary.checkPassRate).toBeNull();
    const disabled = validateJsonText('{}', [{ id: 'x', type: 'required-field', path: 'a', enabled: false }]);
    expect(disabled.summary.totalRules).toBe(0);
    expect(disabled.reviewStatus).toBe('not-run');
  });

  it('disabled rules are excluded and one invalid JSON document reports no fabricated rule results', () => {
    const rules: ValidationRule[] = [
      { id: 'a', type: 'required-field', path: 'a' },
      { id: 'b', type: 'required-field', path: 'b', enabled: false },
    ];
    const r = validateJsonText('{"a":1}', rules);
    expect(r.ruleResults).toHaveLength(1);
    expect(r.summary.totalRules).toBe(1);
    expect(r.summary.passedRules).toBe(1);
    expect(validateJsonText('', rules).jsonError).toMatch(/empty/i);
    expect(validateJsonText('{"__proto__":{"x":1}}', rules).reviewStatus).toBe('invalid-json');
  });
});

describe('advanced deterministic validation rules (F3)', () => {
  it('checks scoped line-item arithmetic and aggregate totals with explicit tolerances', () => {
    const rules: ValidationRule[] = [
      {
        id: 'line',
        type: 'computed-field',
        path: 'lineItems[*].amount',
        targetPath: 'lineItems[*].amount',
        operation: 'product',
        operands: [{ path: 'lineItems[*].quantity' }, { path: 'lineItems[*].unitPrice' }],
      },
      {
        id: 'total',
        type: 'computed-field',
        path: 'totalAmount',
        operation: 'sum',
        operands: [{ path: 'lineItems[*].amount' }, { path: 'discount', sign: -1 }],
        tolerance: 0.01,
      },
      {
        id: 'tax',
        type: 'computed-field',
        path: 'taxAmount',
        operation: 'product',
        operands: [{ path: 'subtotal' }, { path: 'taxRate' }],
        tolerance: 0.01,
      },
    ];
    const valid = validateJsonText(
      JSON.stringify({
        lineItems: [
          { quantity: 2, unitPrice: 10.005, amount: 20.01 },
          { quantity: 3, unitPrice: 4, amount: 12 },
        ],
        discount: 2,
        totalAmount: 30.01,
        subtotal: 100,
        taxRate: 0.2,
        taxAmount: 20,
      }),
      rules,
    );
    expect(valid.reviewStatus).toBe('structurally-valid');
    expect(valid.summary.totalChecks).toBe(4); // two line items + total + tax
    expect(valid.ruleResults.find((r) => r.ruleId === 'line')!.checked).toBe(2);

    const bad = validateJsonText(
      JSON.stringify({
        lineItems: [
          { quantity: 2, unitPrice: 10, amount: 21 },
          { quantity: 3, unitPrice: 4, amount: 12 },
        ],
        discount: 2,
        totalAmount: 32,
        subtotal: 100,
        taxRate: 0.2,
        taxAmount: 25,
      }),
      rules,
    );
    expect(bad.reviewStatus).toBe('structurally-invalid');
    const failed = new Map(bad.failedRules.map((r) => [r.ruleId, r]));
    expect(failed.get('line')!.reasons[0]!.path).toBe('lineItems[0].amount');
    expect(failed.get('total')!.failed).toBe(1);
    expect(failed.get('tax')!.failed).toBe(1);
    // Tolerance accepts float noise but not a real discrepancy.
    expect(validateJsonText(JSON.stringify({ subtotal: 100, taxRate: 0.07, taxAmount: 7.0000001 }), [rules[2]!]).summary.failedRules).toBe(0);
  });

  it('computed-field rejects missing operands, non-numeric targets and too-large errors', () => {
    const rule: ValidationRule = {
      id: 'total',
      type: 'computed-field',
      path: 'total',
      operation: 'sum',
      operands: [{ path: 'items[*].amount' }],
      tolerance: 0.01,
    };
    const missingOperand = validateJsonText(JSON.stringify({ total: 5, items: [] }), [rule]);
    expect(missingOperand.reviewStatus).toBe('structurally-invalid');
    expect(missingOperand.failedRules[0]!.reasons[0]!.message).toMatch(/no value|Missing/i);
    const nonNumeric = validateJsonText(JSON.stringify({ total: '5', items: [{ amount: 5 }] }), [rule]);
    expect(nonNumeric.failedRules[0]!.reasons[0]!.message).toMatch(/finite number/);
    const tooLarge = validateJsonText(JSON.stringify({ total: 5.02, items: [{ amount: 5 }] }), [rule]);
    expect(tooLarge.failedRules[0]!.failed).toBe(1);
    const invalidConfig = validateJsonText('{}', [{ id: 'bad', type: 'computed-field', path: 'total', operands: [] }]);
    expect(invalidConfig.failedRules[0]!.reasons[0]!.message).toMatch(/at least one operand/i);
  });

  it('compares cross-fields and literals with operators and safe tolerances', () => {
    const rules: ValidationRule[] = [
      { id: 'tax', type: 'field-comparison', path: 'tax', comparePath: 'subtotal', operator: 'less-than-or-equal' },
      { id: 'rounding', type: 'field-comparison', path: 'a', comparePath: 'b', operator: 'equals', tolerance: 0.001 },
      { id: 'literal', type: 'field-comparison', path: 'status', compareValue: 'paid', operator: 'equals' },
      { id: 'signed', type: 'field-comparison', path: 'delta', operator: 'greater-than', compareValue: 0 },
      { id: 'pair', type: 'field-comparison', path: 'items[*].net', comparePath: 'items[*].gross', operator: 'less-than' },
    ];
    const ok = validateJsonText(
      JSON.stringify({ tax: 2, subtotal: 10, a: 1.0004, b: 1, status: 'PAID', delta: 0.5, items: [{ gross: 5, net: 4 }, { gross: 3, net: 2 }] }),
      rules,
    );
    expect(ok.summary.failedRules).toBe(0);
    expect(ok.ruleResults.find((r) => r.ruleId === 'pair')!.checked).toBe(2);

    const bad = validateJsonText(
      JSON.stringify({ tax: 11, subtotal: 10, a: 1.1, b: 1, status: 'open', delta: 0, items: [{ gross: 5, net: 6 }] }),
      rules,
    );
    expect(bad.failedRules.map((r) => r.ruleId)).toEqual(expect.arrayContaining(['tax', 'rounding', 'literal', 'signed', 'pair']));
    // Mismatched data kinds fail explicitly instead of coercing.
    const coerced = validateJsonText(JSON.stringify({ tax: '2', subtotal: 10 }), [rules[0]!]);
    expect(coerced.failedRules).toHaveLength(1);
    expect(coerced.failedRules[0]!.reasons[0]!.message).toMatch(/cannot compare/i);
    const configErr = validateJsonText('{}', [{ id: 'x', type: 'field-comparison', path: 'a' }]);
    expect(configErr.failedRules[0]!.reasons[0]!.message).toMatch(/comparePath or compareValue/i);
  });

  it('enforces date ordering across supported ISO formats and equal-date strictness', () => {
    const rule: ValidationRule = { id: 'order', type: 'date-order', path: 'start', targetPath: 'end' };
    expect(validateJsonText(JSON.stringify({ start: '2026-04-17', end: '2026-05-17' }), [rule]).reviewStatus).toBe('structurally-valid');
    expect(validateJsonText(JSON.stringify({ start: '2026-04', end: '2026-04-01' }), [rule]).reviewStatus).toBe('structurally-valid');
    expect(
      validateJsonText(JSON.stringify({ start: '2026-04-17T10:00:00Z', end: '2026-04-17T12:00:00Z' }), [rule]).reviewStatus,
    ).toBe('structurally-valid');
    const violated = validateJsonText(JSON.stringify({ start: '2026-05-18', end: '2026-05-17' }), [rule]);
    expect(violated.reviewStatus).toBe('structurally-invalid');
    expect(violated.failedRules[0]!.reasons[0]!.message).toMatch(/Date order violated/);
    expect(validateJsonText(JSON.stringify({ start: '2026-05-17', end: '2026-05-17' }), [rule]).summary.failedRules).toBe(0);
    const strict = validateJsonText(JSON.stringify({ start: '2026-05-17', end: '2026-05-17' }), [{ ...rule, allowEqual: false }]);
    expect(strict.summary.failedRules).toBe(1);
    const invalidDate = validateJsonText(JSON.stringify({ start: '2026-02-31', end: '2026-05-17' }), [rule]);
    expect(invalidDate.failedRules[0]!.reasons[0]!.message).toMatch(/Invalid ISO date/);
    const missingEnd = validateJsonText(JSON.stringify({ start: '2026-05-17' }), [rule]);
    expect(missingEnd.failedRules).toHaveLength(1);
    expect(missingEnd.failedRules[0]!.reasons[0]!.message).toMatch(/missing/i);
  });

  it('traces values against inline or document source material (strings, numbers, booleans, wildcards)', () => {
    const doc = JSON.stringify({
      source: 'Contract C-44 signed 2026-05-01 for Acme Corp; quantity 12; expedited true; amount 1,250.50.',
      contractId: 'C-44',
      vendor: 'Acme Corp',
      quantity: 12,
      expedited: true,
      amount: 1250.5,
      lines: [{ label: 'Acme Corp' }, { label: 'expedited' }],
    });
    const rules: ValidationRule[] = [
      { id: 'id', type: 'source-match', path: 'contractId', sourcePath: 'source' },
      { id: 'vendor', type: 'source-match', path: 'vendor', sourceText: 'Signed with ACME CORP and partners.' },
      { id: 'qty', type: 'source-match', path: 'quantity', sourcePath: 'source' },
      { id: 'flag', type: 'source-match', path: 'expedited', sourcePath: 'source' },
      { id: 'amount', type: 'source-match', path: 'amount', sourcePath: 'source' },
      { id: 'lines', type: 'source-match', path: 'lines[*].label', sourcePath: 'source' },
    ];
    const ok = validateJsonText(doc, rules);
    expect(ok.summary.failedRules).toBe(0);
    expect(ok.summary.totalChecks).toBe(7);

    // "1" must not falsely match the "10" inside a source number.
    const falsePositive = validateJsonText(
      JSON.stringify({ value: 1 }),
      [{ id: 's', type: 'source-match', path: 'value', sourceText: 'The source says 10 items.' }],
    );
    expect(falsePositive.failedRules).toHaveLength(1);
    expect(falsePositive.failedRules[0]!.reasons[0]!.message).toMatch(/Number 1 was not found/);

    const caseMismatch = validateJsonText(
      JSON.stringify({ v: 'Acme' }),
      [{ id: 's', type: 'source-match', path: 'v', sourceText: 'acme', caseSensitive: true }],
    );
    expect(caseMismatch.summary.failedRules).toBe(1);
    const missingSource = validateJsonText(JSON.stringify({ v: 'x' }), [{ id: 's', type: 'source-match', path: 'v' }]);
    expect(missingSource.failedRules[0]!.reasons[0]!.message).toMatch(/sourceText or sourcePath/);
    const missingSourceField = validateJsonText(JSON.stringify({ v: 'x' }), [{ id: 's', type: 'source-match', path: 'v', sourcePath: 'missing' }]);
    expect(missingSourceField.failedRules[0]!.reasons[0]!.message).toMatch(/missing/i);
    const absentTarget = validateJsonText(JSON.stringify({ source: 'abc' }), [{ id: 's', type: 'source-match', path: 'v', sourcePath: 'source' }]);
    expect(absentTarget.ruleResults[0]!.skipped).toBe(true);
  });

  it('uses only declarative structures (no executable rule expressions)', () => {
    // Unknown rule types and prototype pollution keys are rejected.
    const unknown = validateJsonText('{}', [{ id: 'u', type: 'eval' as never, path: 'x' }]);
    expect(unknown.failedRules[0]!.reasons[0]!.message).toMatch(/Unknown rule type/);
    const polluted = validateJsonText('{"constructor":{"prototype":{"x":1}}}', []);
    expect(polluted.reviewStatus).toBe('invalid-json');
    const unsafePattern = validateJsonText('{"x":"aaaa"}', [{ id: 'p', type: 'pattern', path: 'x', pattern: '(a+)+' }]);
    expect(unsafePattern.failedRules[0]!.reasons[0]!.message).toMatch(/unsafe|Nested quantifier/i);
  });

  it('redacts the validated document from exports unless explicitly requested', () => {
    const secret = 'ZZ-SECRET-INVOICE-BODY-42';
    const doc = JSON.stringify({ text: secret, n: 1 });
    const report = validateJsonText(doc, [{ id: 'text', type: 'length-range', path: 'text', min: 1 }]);
    const jsonDefault = validationReportToJson(report);
    const textDefault = validationReportToText(report);
    const csvDefault = validationRuleResultsToCsv(report);
    expect(jsonDefault).not.toContain(secret);
    expect(textDefault).not.toContain(secret);
    expect(csvDefault).not.toContain(secret);
    expect(JSON.parse(jsonDefault).document).toBeUndefined();
    expect(JSON.parse(jsonDefault).documentIncluded).toBe(false);
    expect(validationReportToJson(report, { includeDocument: true })).toContain(secret);
    expect(validationReportToText(report, { includeDocument: true })).toContain(secret);
    // Exports never mutate the in-memory report or its parsed document.
    expect(report.document).toEqual({ text: secret, n: 1 });
    expect(cloneRules([{ id: 'a', type: 'required-field', path: 'x', label: 'A' }])).not.toBe(report.ruleResults);
    const cloned = cloneRules([{ id: 'a', type: 'required-field', path: 'x' }]);
    expect(cloned).toHaveLength(1);
    expect(cloned[0]!.path).toBe('x');
  });
});
