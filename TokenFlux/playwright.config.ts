import { defineConfig } from '@playwright/test';

/**
 * Browser smoke tests for Velora TokenLab.
 *
 * Uses the locally installed Microsoft Edge (channel: 'msedge') by default so no
 * browser download is required. Override with PW_CHANNEL=chrome or install
 * Playwright browsers and set PW_CHANNEL=chromium.
 *
 * By default the tests run against the production build served by `vite preview`
 * on http://localhost:4173. Start the server yourself or let Playwright do it.
 */
const channel = process.env.PW_CHANNEL || 'msedge';
const baseURL = process.env.PW_BASE_URL || 'http://localhost:4173';

export default defineConfig({
  testDir: './tests/e2e',
  fullyParallel: false,
  workers: 1,
  timeout: 120_000,
  expect: { timeout: 20_000 },
  retries: 0,
  reporter: [['list']],
  outputDir: 'test-results',
  use: {
    baseURL,
    channel: channel === 'chromium' ? undefined : channel,
    headless: true,
    viewport: { width: 1440, height: 900 },
    ignoreHTTPSErrors: true,
    screenshot: 'only-on-failure',
    trace: 'off',
  },
  webServer: process.env.PW_NO_SERVER
    ? undefined
    : {
        command: 'npm run preview',
        url: baseURL,
        reuseExistingServer: true,
        timeout: 60_000,
      },
});
