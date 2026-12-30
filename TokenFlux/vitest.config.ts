import { defineConfig } from 'vitest/config';

// Kept separate from vite.config.ts so the test runner's bundled Vite types do not
// collide with the application's Vite 8 plugin types.
export default defineConfig({
  test: {
    environment: 'node',
    include: ['tests/**/*.test.ts'],
    testTimeout: 60000,
    hookTimeout: 60000,
  },
});
