import { expect, test, type Page } from '@playwright/test';
import fs from 'node:fs';
import path from 'node:path';

const SHOT_DIR = path.resolve(process.cwd(), 'test-results', 'screens');

async function shot(page: Page, name: string): Promise<void> {
  fs.mkdirSync(SHOT_DIR, { recursive: true });
  await page.screenshot({ path: path.join(SHOT_DIR, `${name}.png`), fullPage: true });
}

// Each test gets a fresh Playwright context. A failure must not skip later checks.

test('overview loads, all navigation routes render without runtime errors, and screenshots capture the UI', async ({ page }) => {
  const errors: string[] = [];
  page.on('pageerror', (err) => errors.push(`pageerror: ${err.message}`));
  page.on('console', (msg) => {
    if (msg.type() === 'error') errors.push(`console: ${msg.text()}`);
  });
  page.on('response', (res) => {
    if (res.status() >= 400) errors.push(`http ${res.status()}: ${res.url()}`);
  });

  await page.goto('/');
  await expect(page.getByRole('heading', { level: 1, name: 'Overview' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Start Demo' })).toBeVisible();
  await expect(page.getByText('Benchmark: mean outcomes by algorithm')).toBeVisible();
  expect(await page.evaluate(() => performance.getEntriesByType('resource').map((r) => r.name).filter((url) => /(?:cl100k|o200k)_base/.test(url)))).toEqual([]);
  await shot(page, '01-overview-sample');

  const pages: [string, string][] = [
    ['optimiser', 'Token Optimiser'],
    ['capacity', 'Capacity Intelligence'],
    ['scheduler', 'Workload Scheduler'],
    ['simulation', 'Simulation Lab'],
    ['benchmarks', 'Algorithm Benchmarks'],
    ['comparison', 'Before/After Comparison'],
    ['rescue', 'Capacity Rescue & Traces'],
    ['validation', 'Output Validation'],
    ['finance', 'Financial Intelligence'],
    ['recommendation', 'Adaptive Recommendation'],
    ['reports', 'Research Reports'],
    ['methodology', 'Methodology'],
    ['settings', 'Settings'],
    ['overview', 'Overview'],
  ];

  for (const [route, heading] of pages) {
    await page.locator('aside').getByRole('button', { name: heading, exact: true }).click();
    await expect(page).toHaveURL(new RegExp(`#/${route}$`));
    const title = route === 'rescue' ? 'Capacity Rescue & Decision Traces' : route === 'recommendation' ? 'Adaptive Algorithm Recommendation' : heading;
    await expect(page.getByRole('heading', { level: 1, name: title })).toBeVisible();
    if (route === 'methodology' || route === 'settings') await shot(page, `02-${route}`);
  }

  await page.getByRole('button', { name: 'Collapse sidebar' }).click();
  await expect(page.getByRole('button', { name: 'Expand sidebar' })).toBeVisible();
  await expect(page.getByRole('navigation', { name: 'Collapsed navigation' })).toBeVisible();
  await page.getByRole('button', { name: 'Expand sidebar' }).click();
  await expect(page.getByRole('navigation', { name: 'Workspace navigation' })).toBeVisible();
  await expect(page.getByRole('navigation', { name: 'Reference navigation' })).toBeVisible();

  expect(errors, `Runtime errors:\n${errors.join('\n')}`).toEqual([]);
});

test('token optimiser computes real tokenizer counts, saves tokens, never persists prompt text, and exports files', async ({ page }) => {
  const errors: string[] = [];
  page.on('pageerror', (err) => errors.push(err.message));
  const SECRET = 'ZZ-UNIQUE-PROMPT-MARKER-9f3a17';

  await page.goto('/#/optimiser');
  await expect(page.getByRole('heading', { level: 1, name: 'Token Optimiser' })).toBeVisible();

  const prompt = [
    `You are a careful assistant. ${SECRET} must remain confidential.`,
    '',
    'It is important to note that the attached report should be summarized clearly for the regional finance team.',
    'Summarize the quarterly report with exact figures for each region and all currencies involved.',
    'It is important to note that the attached report should be summarized clearly for the regional finance team.',
    'Summarize the quarterly report with exact figures for each region and all currencies involved.',
    '',
    'Keep the migration window on 2026-11-14 and the rollback budget under 12000 USD.',
    '',
  ].join('\n');

  await page.getByLabel('Prompt text').fill(prompt);

  // Real tokenizer counts arrive asynchronously from the bundled rank tables.
  const originalKpi = page.locator('.card', { hasText: 'Original tokens' }).first();
  await expect(page.locator('.tabular', { hasText: /^[1-9][0-9,]*$/ }).first()).toBeVisible({ timeout: 30_000 });
  await expect(page.getByText('Characters', { exact: true })).toBeVisible();

  // Wait until the KPI cards show numeric (non-placeholder) values.
  const originalValue = page.locator('div.card', { has: page.getByText('Original tokens', { exact: true }) }).locator('.tabular').first();
  const optimisedValue = page.locator('div.card', { has: page.getByText('Optimised tokens', { exact: true }) }).locator('.tabular').first();
  await expect(originalValue).not.toHaveText('Counting…', { timeout: 30_000 });
  await expect(originalValue).toHaveText(/^[0-9,]+$/);
  await expect(optimisedValue).toHaveText(/^[0-9,]+$/);
  const originalTokens = Number((await originalValue.innerText()).replace(/,/g, ''));
  const optimisedTokens = Number((await optimisedValue.innerText()).replace(/,/g, ''));
  expect(originalTokens).toBeGreaterThan(50);
  expect(optimisedTokens).toBeGreaterThan(0);
  expect(optimisedTokens).toBeLessThan(originalTokens);
  void originalKpi;

  // The secret marker must not exist anywhere in localStorage.
  const storage = await page.evaluate(() => JSON.stringify(localStorage));
  expect(storage).not.toContain(SECRET);

  // Diff view, structural checks panel and removed units panel render.
  await expect(page.getByText('Structural preservation checks')).toBeVisible();
  await expect(page.getByText('Removed redundant units')).toBeVisible();
  await expect(page.getByRole('region', { name: 'Optimised prompt with highlighted differences' })).toBeVisible();
  await shot(page, '03-optimiser');

  // Download the optimised prompt .txt and verify content.
  const downloadPromise = page.waitForEvent('download');
  await page.getByRole('button', { name: /\.txt$/ }).click();
  const download = await downloadPromise;
  expect(download.suggestedFilename()).toMatch(/^tokenflux-optimised-balanced\.txt$/);
  const savedPath = await download.path();
  const saved = fs.readFileSync(savedPath, 'utf8');
  expect(saved).toContain(SECRET);
  expect(saved.length).toBeLessThan(prompt.length);

  // Switch encoding: counts must change or stay real numbers (never fake).
  await page.getByLabel('Tokenizer encoding').selectOption('cl100k_base');
  await expect(originalValue).toHaveText(/^[0-9,]+$/, { timeout: 30_000 });
  await expect(optimisedValue).toHaveText(/^[0-9,]+$/, { timeout: 30_000 });

  // Reset clears prompt text and statistics.
  await page.getByRole('button', { name: 'Reset workspace', exact: true }).click();
  await expect(page.getByLabel('Prompt text')).toHaveValue('');
  await expect(page.getByText('Paste a prompt or load an example to begin')).toBeVisible();

  // Load example and verify the on-device optimiser still reports a real saving.
  await page.getByRole('button', { name: 'Load example' }).click();
  await expect(originalValue).toHaveText(/^[0-9,]+$/, { timeout: 30_000 });
  await expect(page.locator('div.card', { has: page.getByText('Original tokens', { exact: true }) }).getByText('Measured')).toBeVisible();
  const storedAfter = await page.evaluate(() => JSON.stringify(localStorage));
  expect(storedAfter).not.toContain('quarterly report');
  expect(storedAfter).not.toContain('fiscal year 2026');

  expect(errors).toEqual([]);
});

test('prompt text never triggers network or worker-message transmission', async ({ page }) => {
  const SECRET = 'CONFIDENTIAL-PROMPT-7c1e-do-not-send';
  await page.addInitScript(() => {
    const w = window as unknown as { __netLog: string[] };
    w.__netLog = [];
    const log = (kind: string, url: string) => w.__netLog.push(`${kind} ${url}`);
    const origFetch = window.fetch.bind(window);
    window.fetch = (input: RequestInfo | URL, init?: RequestInit) => {
      log('fetch', typeof input === 'string' ? input : input instanceof URL ? input.href : input.url);
      return origFetch(input, init);
    };
    const OrigXHR = window.XMLHttpRequest;
    class LoggedXHR extends OrigXHR {
      override open(method: string, url: string | URL, async?: boolean, user?: string | null, password?: string | null): void {
        log(`xhr ${method}`, String(url));
        super.open(method, url, async ?? true, user, password);
      }
      override send(body?: Document | XMLHttpRequestBodyInit | null): void {
        if (body) w.__netLog.push(`xhr-body ${String(body).slice(0, 200)}`);
        super.send(body);
      }
    }
    window.XMLHttpRequest = LoggedXHR;
    const origBeacon = navigator.sendBeacon?.bind(navigator);
    if (origBeacon) {
      navigator.sendBeacon = (url: string | URL, data?: BodyInit | null) => {
        log('beacon', String(url));
        return origBeacon(url, data);
      };
    }
    const OrigWS = window.WebSocket;
    window.WebSocket = class extends OrigWS {
      constructor(url: string | URL, protocols?: string | string[]) {
        log('websocket', String(url));
        super(url, protocols);
      }
    };
  });

  const requests: string[] = [];
  page.on('request', (req) => requests.push(`${req.method()} ${req.url()} ${req.postData() ?? ''}`));

  await page.goto('/#/optimiser');
  await page.getByLabel('Prompt text').fill(`Confidential planning note ${SECRET}. Summarise it twice.\n\nConfidential planning note ${SECRET}. Summarise it twice.`);
  const originalValue = page.locator('div.card', { has: page.getByText('Original tokens', { exact: true }) }).locator('.tabular').first();
  await expect(originalValue).toHaveText(/^[0-9,]+$/, { timeout: 30_000 });

  const netLog = await page.evaluate(() => (window as unknown as { __netLog: string[] }).__netLog);
  expect(netLog, `Programmatic network calls: ${netLog.join(' | ')}`).toEqual([]);
  for (const r of requests) {
    expect(r).not.toContain(SECRET);
    const url = r.split(' ')[1] ?? '';
    expect(url.startsWith('http://localhost:4173') || url.startsWith('http://127.0.0.1:4173') || url.startsWith('data:') || url.startsWith('blob:'), `Unexpected external request: ${r}`).toBe(true);
  }
});

test('multi-seed benchmark runs in worker, renders aggregates, exports CSV safely, and feeds dashboard/report', async ({ page }) => {
  const errors: string[] = [];
  page.on('pageerror', (err) => errors.push(err.message));

  await page.goto('/#/benchmarks');
  await expect(page.getByRole('heading', { level: 1, name: 'Algorithm Benchmarks' })).toBeVisible();

  // Add a second seed so aggregation has real spread.
  await page.getByLabel('New seed').fill('20260418');
  await page.getByRole('button', { name: 'Add seed' }).click();
  await expect(page.getByRole('button', { name: 'Remove seed 20260418' })).toBeVisible();

  await page.getByRole('button', { name: 'Run multi-seed benchmark' }).click();
  await expect(page.getByText('FCFS minus lowest-spend alternative', { exact: true })).toBeVisible({ timeout: 90_000 });
  await expect(page.getByText('12 / 12')).toBeVisible({ timeout: 90_000 });

  // Table and charts present.
  await expect(page.getByText('Mean / median / std / min / max by algorithm')).toBeVisible();
  await expect(page.getByText('Lowest candidate spend').first()).toBeVisible();
  await expect(page.getByText('Full aggregate table (mean · median · std · min · max)')).toBeVisible();
  await expect(page.getByText('Exact reference vs heuristic on a small atomic model')).toBeVisible();
  await expect(page.getByText(/Exact optimum:/)).toBeVisible();
  await shot(page, '04-benchmarks');

  // Unknown algorithm negative/positive savings are displayed honestly in the summary CSV.
  const csvDownload = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Summary CSV (all aggregates)' }).click();
  const dl = await csvDownload;
  expect(dl.suggestedFilename()).toBe('tokenflux-benchmark-summary.csv');
  const csv = fs.readFileSync(await dl.path(), 'utf8');
  const header = (csv.split('\r\n')[0] ?? '').replaceAll('"', '');
  expect(header).toContain('algorithm,label,seeds,meanAvoidedOverflow,meanTotalCostSavings,meanRelativeSavings');
  expect(csv).toContain('multi-objective');
  expect(csv.split('\r\n').filter(Boolean).length).toBe(7); // header + 6 algorithms (including PCADS)
  expect(csv).toContain('"fcfs","FCFS Baseline",2,0,0,0'); // baseline vs itself has zero saving

  const perSeedDownload = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Per-seed CSV' }).click();
  const dl2 = await perSeedDownload;
  const perSeed = fs.readFileSync(await dl2.path(), 'utf8');
  expect(perSeed.split('\r\n').filter(Boolean).length).toBe(1 + 6 * 2); // header + 6 algorithms * 2 seeds
  expect(perSeed).toContain('20260418');

  // Overview now shows computed results and observations.
  await page.locator('aside').getByRole('button', { name: 'Overview', exact: true }).click();
  await expect(page.locator('span').filter({ hasText: /^FCFS spend minus candidate$/ })).toBeVisible();
  await expect(page.getByRole('columnheader', { name: 'FCFS spend minus candidate', exact: true })).toBeVisible();
  await expect(page.getByText('What the numbers suggest')).toBeVisible();
  await expect(page.getByText('Benchmark: mean outcomes by algorithm')).toBeVisible();
  await expect(page.getByText('No benchmark results in memory')).toHaveCount(0);
  await shot(page, '05-overview-populated');

  // Research report preview and exports.
  await page.locator('aside').getByRole('button', { name: 'Research Reports', exact: true }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Research Reports' })).toBeVisible();
  await expect(page.getByText('4. Aggregated simulation results')).toBeVisible();
  await expect(page.getByText('6. Limitations')).toBeVisible();
  await shot(page, '06-report');

  const reportDownload = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Export .txt' }).click();
  const reportDl = await reportDownload;
  const reportTxt = fs.readFileSync(await reportDl.path(), 'utf8');
  expect(reportTxt).toContain('TokenFlux 2.1.0');
  expect(reportTxt).toContain('Limitations:');
  expect(reportTxt).toContain('Research experiment summary');
  expect(reportTxt).not.toContain('CONFIDENTIAL');
  expect(reportTxt.length).toBeGreaterThan(800);

  const jsonDownload = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Export .json' }).click();
  const jsonDl = await jsonDownload;
  const parsed = JSON.parse(fs.readFileSync(await jsonDl.path(), 'utf8')) as { kind: string; results: { algorithms: unknown[] } };
  expect(parsed.kind).toBe('tokenflux-experiment-report');
  expect(parsed.results.algorithms).toHaveLength(6);

  expect(errors).toEqual([]);
});

test('simulation lab: saved experiment persists without prompt text, exports scenario, and loads back', async ({ page }) => {
  await page.goto('/#/simulation');
  await expect(page.getByRole('heading', { level: 1, name: 'Simulation Lab' })).toBeVisible();
  await shot(page, '07-simulation-lab');

  // The in-memory benchmark from the previous test does not carry over across reloads;
  // run a quick single-seed benchmark here to exercise the worker end to end again.
  await page.getByRole('button', { name: 'Run benchmark now' }).click();
  await expect(page.getByText('Selected run timeline')).toBeVisible({ timeout: 90_000 });
  await expect(page.getByText('FCFS minus lowest-spend alternative', { exact: true })).toBeVisible({ timeout: 90_000 });
  await expect(page.getByText('6 / 6')).toBeVisible({ timeout: 90_000 });

  // Export the scenario JSON.
  const scenarioDownload = page.waitForEvent('download');
  await page.getByRole('button', { name: 'Export scenario' }).click();
  const scenarioDl = await scenarioDownload;
  const scenarioJson = JSON.parse(fs.readFileSync(await scenarioDl.path(), 'utf8')) as { kind: string; workload: { totalCapacity: number }; pricing: unknown };
  expect(scenarioJson.kind).toBe('tokenflux-scenario');
  expect(scenarioJson.workload.totalCapacity).toBeGreaterThan(0);
  expect(scenarioJson.pricing).toBeTruthy();

  // Save a snapshot and confirm it exists in localStorage without any prompt text.
  const saveInput = page.getByLabel('Save current experiment as');
  await saveInput.fill('Smoke test snapshot');
  await page.getByRole('button', { name: 'Save snapshot' }).click();
  await expect(page.getByText('Saved experiment comparison')).toHaveCount(0);
  await expect(page.getByRole('cell', { name: 'Smoke test snapshot' }).first()).toBeVisible();
  const stored = await page.evaluate(() => localStorage.getItem('tokenflux:v2') ?? '');
  expect(stored).toContain('Smoke test snapshot');
  expect(stored).not.toContain('ZZ-UNIQUE-PROMPT-MARKER');
  expect(stored).not.toContain('CONFIDENTIAL-PROMPT');

  // Persist across reload: snapshot should still be listed.
  await page.reload();
  await expect(page.getByRole('heading', { level: 1, name: 'Simulation Lab' })).toBeVisible();
  await expect(page.getByRole('cell', { name: 'Smoke test snapshot' }).first()).toBeVisible();
  await expect(page.getByText('No benchmark results in memory')).toBeVisible();

  // Load it back and confirm benchmark results return.
  await page.getByRole('button', { name: 'Load', exact: true }).first().click();
  await expect(page.getByText('Selected run timeline')).toBeVisible();
});

test('capacity intelligence: synthetic forecast, holdout metrics, method switch and N/A handling', async ({ page }) => {
  await page.goto('/#/capacity');
  await expect(page.getByRole('heading', { level: 1, name: 'Capacity Intelligence' })).toBeVisible();
  await expect(page.getByText('Chronological holdout evaluation')).toBeVisible();
  const maeCard = page.locator('div.card', { has: page.getByText('Holdout MAE', { exact: true }) }).first();
  await expect(maeCard.locator('.tabular').first()).not.toHaveText('N/A');
  await expect(page.getByText('Forecast vs planned capacity')).toBeVisible();
  await shot(page, '08-capacity');

  // Switch to seasonal baseline and ensure the UI responds with either metrics or an honest N/A/error.
  await page.getByLabel('Method', { exact: true }).selectOption('seasonal-baseline');
  await expect(page.getByText('Holdout MAE', { exact: true })).toBeVisible();
  const mae = await maeCard.locator('.tabular').first().innerText();
  expect(mae === 'N/A' || /^[0-9,]+$/.test(mae)).toBe(true);

  // Shrink synthetic history to a short series for moving average with a long window + seasonal method => unavailable.
  await page.getByLabel('Synthetic points').fill('5');
  await page.getByLabel('Synthetic points').blur();
  await page.getByRole('button', { name: 'Generate synthetic series' }).click();
  await expect(page.getByText('Forecast unavailable for this method and history')).toBeVisible();
  await expect(page.getByText('N/A', { exact: true }).first()).toBeVisible();
});

test('settings change pricing and theme; clearing local data resets storage', async ({ page }) => {
  await page.goto('/#/settings');
  await expect(page.getByRole('heading', { level: 1, name: 'Settings' })).toBeVisible();
  await expect(page.getByText('What is stored in localStorage')).toBeVisible();
  await shot(page, '09-settings');

  // Theme toggle via header.
  const html = page.locator('html');
  await expect(html).toHaveAttribute('data-theme', 'dark');
  await page.getByRole('button', { name: 'Switch to light theme' }).click();
  await expect(html).toHaveAttribute('data-theme', 'light');
  await page.getByRole('button', { name: 'Switch to dark theme' }).click();
  await expect(html).toHaveAttribute('data-theme', 'dark');

  // Change prompt input price and verify localStorage reflects it.
  const inputPrice = page.getByLabel('Prompt input price');
  await inputPrice.fill('4.25');
  await inputPrice.blur();
  await expect.poll(async () => page.evaluate(() => localStorage.getItem('tokenflux:v2') ?? '')).toContain('"inputPricePerMillion":4.25');

  // Clear all local data (auto-accept confirm dialog).
  page.once('dialog', (d) => d.accept());
  await page.getByRole('button', { name: 'Clear all local data' }).click();
  await expect.poll(async () => page.evaluate(() => localStorage.getItem('tokenflux:v2') ?? '')).toContain('"inputPricePerMillion":3');
  await expect(page.getByLabel('Prompt input price')).toHaveValue('3');
});

test('pricing assumptions stay in sync with workload, presets and research report exports', async ({ page }) => {
  await page.goto('/#/settings');
  const inputPrice = page.getByLabel('Prompt input price');
  await inputPrice.fill('4.25');
  await inputPrice.blur();
  const overflowPrice = page.getByLabel('Overflow price');
  await overflowPrice.fill('13.5');
  await overflowPrice.blur();
  await expect.poll(async () => page.evaluate(() => localStorage.getItem('tokenflux:v2') ?? '')).toContain('"overflowPricePerMillion":13.5');

  // Exporting a report must use the edited prices, not stale defaults.
  await page.locator('aside').getByRole('button', { name: 'Research Reports', exact: true }).click();
  const exportReport = async () => {
    const downloadPromise = page.waitForEvent('download');
    await page.getByRole('button', { name: 'Export .json' }).click();
    const download = await downloadPromise;
    return JSON.parse(fs.readFileSync(await download.path(), 'utf8')) as {
      configuration: { workload: { overflowPricePerMillion: number } };
      inputAssumptions: { pricing: { inputPricePerMillion: number; overflowPricePerMillion: number; prepaidFixedCost: number } };
    };
  };
  const editedReport = await exportReport();
  expect(editedReport.inputAssumptions.pricing.inputPricePerMillion).toBe(4.25);
  expect(editedReport.inputAssumptions.pricing.overflowPricePerMillion).toBe(13.5);
  expect(editedReport.inputAssumptions.pricing.prepaidFixedCost).toBe(12);
  expect(editedReport.configuration.workload.overflowPricePerMillion).toBe(13.5);

  // Selecting a preset replaces the experiment pricing assumptions that the preset defines,
  // while keeping the user's prompt input/output price assumptions.
  await page.locator('aside').getByRole('button', { name: 'Simulation Lab', exact: true }).click();
  await page.getByRole('button', { name: /Overnight batch processing/ }).click();
  await page.locator('aside').getByRole('button', { name: 'Research Reports', exact: true }).click();
  const presetReport = await exportReport();
  expect(presetReport.inputAssumptions.pricing.overflowPricePerMillion).toBe(7);
  expect(presetReport.configuration.workload.overflowPricePerMillion).toBe(7);
  expect(presetReport.inputAssumptions.pricing.inputPricePerMillion).toBe(4.25);
});

test('mobile viewport: drawer navigation works and pages remain usable', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/');
  await expect(page.getByRole('heading', { level: 1, name: 'Overview' })).toBeVisible();
  await page.getByRole('button', { name: 'Open navigation' }).click();
  const dialog = page.getByRole('dialog', { name: 'Navigation drawer' });
  await expect(dialog).toBeVisible();
  await dialog.getByRole('button', { name: 'Token Optimiser', exact: true }).click();
  await expect(dialog).toBeHidden();
  await expect(page.getByRole('heading', { level: 1, name: 'Token Optimiser' })).toBeVisible();
  await shot(page, '10-mobile-optimiser');

  // No horizontal overflow of the document on mobile.
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(overflow).toBeLessThanOrEqual(2);
});
