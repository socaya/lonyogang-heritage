import { startEphemeralPostgres, type EphemeralPostgres } from './pg_test_db.js';

/**
 * Starts a single ephemeral native PostgreSQL cluster once for the entire
 * Vitest run (unless `TEST_DATABASE_URL` is already provided) and exports its
 * admin URI in `TEST_DATABASE_URL`. Each test file creates and drops its own
 * isolated database inside this shared cluster, avoiding per-file cluster
 * startup overhead and macOS SysV shared-memory segment limits.
 */
export default async function globalSetup(): Promise<() => Promise<void>> {
  if (process.env['TEST_DATABASE_URL']?.trim()) {
    return async () => {};
  }

  let cluster: EphemeralPostgres | undefined;
  try {
    cluster = await startEphemeralPostgres();
    const adminUrl = new URL(cluster.connectionUri);
    adminUrl.pathname = '/postgres';
    process.env['TEST_DATABASE_URL'] = adminUrl.toString();
  } catch {
    // Allow non-DB unit test files (e.g. keystore, security_hardening_unit)
    // to run even when native Postgres binaries or shared memory are unavailable.
    return async () => {};
  }

  return async () => {
    delete process.env['TEST_DATABASE_URL'];
    await cluster?.stop();
  };
}
