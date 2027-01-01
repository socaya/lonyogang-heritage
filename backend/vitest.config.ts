import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    testTimeout: 120_000,
    hookTimeout: 120_000,
    include: ['tests/**/*.test.ts'],
    globalSetup: ['./tests/support/global_setup.ts'],
    globals: false,
    environment: 'node',
  },
});
