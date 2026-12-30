import { test, expect, type Page } from '@playwright/test';

function monitor(page: Page) {
  const errors: string[] = [];
  page.on('pageerror', (error) => errors.push(error.message));
  page.on('console', (msg) => { if (msg.type() === 'error') errors.push(msg.text()); });
  page.on('request', (req) => {
    if (/^https?:/.test(req.url()) && new URL(req.url()).origin !== new URL(page.url() === 'about:blank' ? req.url() : page.url()).origin) errors.push(req.url());
  });
  page.on('response', (res) => { if (res.status() >= 400) errors.push(res.url()); });
  return errors;
}

test('fourteen routes at seven sizes, local requests and no document overflow', async ({ page }) => {
  const errors = monitor(page);
  await page.goto('/');
  await expect(page.getByRole('button', { name: 'Start Demo' })).toBeVisible();
  const initial = await page.evaluate(() => ({
    readyMs: Math.round(performance.now()),
    jsBytes: (performance.getEntriesByType('resource') as PerformanceResourceTiming[])
      .filter(r => r.name.endsWith('.js')).reduce((n, r) => n + r.decodedBodySize, 0),
    deferred: performance.getEntriesByType('resource').filter(r => /InteractiveDemo|(?:cl100k|o200k)_base/.test(r.name)).length,
  }));
  console.log('Overview observed ready', initial);
  expect(initial.deferred).toBe(0);
  const chart = page.locator('main .recharts-wrapper').first();
  await chart.hover();
  await expect(chart.locator('[data-chart-tooltip]')).toBeVisible();
  await expect(page.getByText('Lowest candidate spend', { exact: true })).toHaveCount(3);
  await page.evaluate(() => window.scrollTo(0, 0));
  const routes = ['overview', 'scheduler', 'simulation', 'benchmarks', 'comparison', 'rescue', 'finance',
    'recommendation', 'validation', 'reports', 'capacity', 'settings', 'methodology', 'optimiser'];
  for (const route of routes) {
    const previous = await page.locator('h1').first().textContent();
    if (route !== 'overview') {
      await page.evaluate((r) => { location.hash = '/' + r; }, route);
      await expect(page.locator('h1').first()).not.toHaveText(previous!);
    }
    await expect(page.locator('main h1:visible')).toHaveCount(1);
    for (const [width, height] of [[360, 800], [390, 844], [768, 1024], [1024, 768], [1366, 768], [1440, 900], [1920, 1080]] as const) {
      await page.setViewportSize({ width, height });
      const overflow = () => page.evaluate(async () => {
        await new Promise(requestAnimationFrame);
        await new Promise(requestAnimationFrame);
        const doc = document.documentElement;
        return doc.scrollWidth - doc.clientWidth;
      });
      await expect.soft.poll(overflow, { message: `${route} at ${width}`, timeout: 1500 }).toBeLessThanOrEqual(2);
      if ((route === 'overview' && width === 360) || (route === 'finance' && width === 768)) {
        await page.screenshot({ path: `test-results/screens/${route}-${width}.png` });
      }
    }
  }
  expect(errors).toEqual([]);
});

for (const width of [360, 1366]) {
  test(`guided demo controls, focus, validation and changing assumptions at ${width}`, async ({ page }) => {
    const errors = monitor(page);
    await page.setViewportSize({ width, height: width === 360 ? 800 : 768 });
    await page.goto('/');
    const open = page.getByRole('button', { name: 'Start Demo' });
    const modal = page.getByRole('dialog', { name: 'Interactive guided demo' });
    const click = (name: string) => modal.getByRole('button', { name, exact: true }).click();
    const persisted = await page.evaluate(() => localStorage.getItem('tokenflux:v2'));
    await open.click();
    await expect(modal).toBeFocused();
    await expect(page.locator('#root')).toHaveJSProperty('inert', true);
    await page.keyboard.press('Shift+Tab');
    await expect(modal.getByRole('button', { name: 'Next' })).toBeFocused();
    await page.keyboard.press('Tab');
    await expect(modal.getByRole('button', { name: 'Skip' })).toBeFocused();
    await page.keyboard.press('Escape');
    await expect(open).toBeFocused();
    for (const name of ['Skip', 'Exit guided demo']) {
      await open.click();
      await click(name);
      await expect(modal).toHaveCount(0);
    }
    await open.click();
    await click('Count tokens');
    await expect(modal.getByText(/cl100k_base · \d+ → \d+ tokens · difference [1-9]/)).toBeVisible();
    await click('Next');
    await expect(modal.getByRole('heading', { name: 'Prepaid capacity' })).toBeVisible();
    await click('Previous');
    await expect(modal.getByText('Step 1 of 6', { exact: false })).toBeVisible();
    await click('Next');
    await click('Next');
    await expect(modal.getByRole('heading', { name: 'Scheduling simulation' })).toBeVisible();
    await click('Next');
    await modal.getByLabel('Inspect policy').selectOption('pcads');
    await expect(modal.getByLabel('Inspect policy')).toHaveValue('pcads');
    await click('Next');
    await expect(modal.getByText('14 rules failed · 11 passed · 1 skipped', { exact: true })).toBeVisible();
    await click('Valid example');
    await expect(modal.getByText('Passed all enabled structural rules')).toBeVisible();
    await modal.getByText('Passed all enabled structural rules').scrollIntoViewIfNeeded();
    await page.screenshot({ path: `test-results/screens/invoice-demo-${width}.png` });
    await click('Invalid example');
    await expect(modal.getByText('14 rules failed · 11 passed · 1 skipped', { exact: true })).toBeVisible();
    await click('Next');
    await expect(modal.getByText('Predictive Capacity-Aware Deferred Scheduling', { exact: true })).toBeVisible();
    const seed = modal.getByLabel('Scenario seed');
    const original = await seed.inputValue();
    const rate = modal.getByLabel('Per-attempt failure rate');
    const before = await modal.getByText(/relative · seed/).innerText();
    await seed.fill('17');
    await expect(modal.getByText(/relative · seed 17 ·/)).toBeVisible();
    await rate.press('End');
    await expect(modal.getByText(/relative · seed/)).not.toHaveText(before);
    await click('Reset values');
    await expect(seed).toHaveValue(original);
    await expect(modal.getByText(/relative · seed/)).toHaveText(before);
    await click('Restart');
    await expect(modal.getByText('Step 1 of 6', { exact: false })).toBeVisible();
    await modal.getByRole('tab', { name: /Explore independently/ }).click();
    await expect(modal.getByText('Research evidence and limitations')).toBeVisible();
    await click('Finish demo');
    expect(await page.evaluate(() => localStorage.getItem('tokenflux:v2'))).toBe(persisted);
    await expect(open).toBeFocused();
    await expect(page.locator('#root')).toHaveJSProperty('inert', false);
    expect(errors).toEqual([]);
  });
}

test('all example pairs and two-task rescue example', async ({ page }) => {
  const errors = monitor(page);
  await page.goto('/#/validation');
  const dataset = page.getByLabel('Example dataset', { exact: true });
  await expect(dataset.locator('option')).toHaveCount(7);
  for (let i = 0; i < 7; i++) {
    await dataset.selectOption({ index: i });
    await page.getByRole('button', { name: 'Valid example', exact: true }).first().click();
    await expect(page.getByText(/^Structurally valid —/)).toBeVisible();
    await page.getByRole('button', { name: 'Invalid example', exact: true }).first().click();
    await expect(page.getByText(/^(Structurally invalid|Invalid JSON) —/)).toBeVisible();
  }
  await page.goto('/#/rescue');
  await page.getByRole('button', { name: 'Try two-task rescue example' }).click();
  await expect(page.getByLabel('Scheduling policy')).toHaveValue('pcads');
  await expect(page.getByText('60', { exact: true }).first()).toBeVisible();
  await expect(page.getByText(/All checks passed: yes/)).toBeVisible();
  await page.screenshot({ path: 'test-results/screens/two-task-rescue.png' });
  expect(errors).toEqual([]);
});

test('cancel a large benchmark then run a detailed PCADS simulation', async ({ page }) => {
  const errors = monitor(page);
  await page.goto('/#/simulation');
  await page.getByLabel('Task count', { exact: true }).selectOption('10000');
  await page.locator('#seed-list').fill('101,102,103,104,105');
  await page.locator('#seed-list').blur();
  await page.getByRole('button', { name: 'Run benchmark now' }).click();
  const started = Date.now();
  await page.getByRole('button', { name: 'Cancel run', exact: true }).click();
  await expect(page.getByText(/Cancelled before a complete seed|Benchmark cancelled after/).first()).toBeVisible();
  console.log('Cancel request through visible acknowledgement (ms)', Date.now() - started);
  await page.goto('/#/scheduler');
  await page.getByLabel('Algorithm', { exact: true }).selectOption('pcads');
  await page.getByRole('button', { name: 'Run selected algorithm' }).click();
  await expect(page.getByText('10,000 tasks after spikes')).toBeVisible();
  await expect(page.getByText('Total estimated cost', { exact: true })).toBeVisible();
  expect(errors).toEqual([]);
});
