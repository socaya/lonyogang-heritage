import { readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { generateKeyPairSync } from 'node:crypto';
import pg from 'pg';
import type { FastifyInstance } from 'fastify';
import { generateMasterKeyBase64, LocalKms } from '../../src/kms.js';
import { loadConfig } from '../../src/config.js';
import { assembleServices, buildServer } from '../../src/http/server.js';
import { MockBankProvider } from '../../src/services/aggregation.js';
import { LocalKeyStore } from '../../src/services/keystore.js';
import { ConsoleOtpDispatcher } from '../../src/services/otp_dispatcher.js';
import { startEphemeralPostgres } from './pg_test_db.js';

const migrationsDir = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..', '..', 'migrations');

export interface Harness {
  app: FastifyInstance;
  pool: pg.Pool;
  teardown: () => Promise<void>;
  config: ReturnType<typeof loadConfig>;
  services: ReturnType<typeof assembleServices>;
  otp: ConsoleOtpDispatcher;
}

export async function startHarness(): Promise<Harness> {
  const db = await startEphemeralPostgres();

  const pool = new pg.Pool({ connectionString: db.connectionUri });
  let app: FastifyInstance | undefined;
  try {
    await applyMigrations(pool);

    const { publicKey, privateKey } = generateKeyPairSync('ed25519');
    const jwtPrivatePem = privateKey.export({ format: 'pem', type: 'pkcs8' }).toString();
    const jwtPublicPem = publicKey.export({ format: 'pem', type: 'spki' }).toString();

    const env = {
      ...process.env,
      NODE_ENV: 'test',
      PORT: '0',
      LOG_LEVEL: 'error',
      DATABASE_URL: db.connectionUri,
      JWT_PRIVATE_KEY_PEM: jwtPrivatePem,
      JWT_PUBLIC_KEY_PEM: jwtPublicPem,
      JWT_ACCESS_TTL_SECONDS: '900',
      JWT_REFRESH_TTL_SECONDS: '2592000',
      PASSWORD_PEPPER: 'test-pepper',
      RP_ID: 'localhost',
      RP_NAME: 'LonyoGang Test',
      RP_ORIGIN: 'http://localhost',
      KMS_MASTER_KEY_B64: generateMasterKeyBase64(),
      FX_PROVIDER: 'mock',
    };
    const config = loadConfig(env as NodeJS.ProcessEnv);
    const kms = new LocalKeyStore(new LocalKms(config.KMS_MASTER_KEY_B64!));
    const otp = new ConsoleOtpDispatcher();
    const services = assembleServices(config, pool, kms, { otpDispatcher: otp });
    // Stub out S3 — we don't start a real MinIO in the test harness; attachment
    // tests use an in-memory adapter test where the bucket pre-flight is skipped.
    app = await buildServer(config, services, { db: pool, kms });
    await app.ready();

    return {
      app,
      pool,
      config,
      services,
      otp,
      teardown: async () => {
        await app?.close();
        await pool.end();
        await db.stop();
      },
    };
  } catch (err) {
    await app?.close().catch(() => undefined);
    await pool.end().catch(() => undefined);
    await db.stop().catch(() => undefined);
    throw err;
  }
}

async function applyMigrations(pool: pg.Pool): Promise<void> {
  const files = readdirSync(migrationsDir)
    .filter((f) => f.endsWith('.sql'))
    .sort();
  const client = await pool.connect();
  try {
    for (const file of files) {
      const sql = readFileSync(path.join(migrationsDir, file), 'utf-8');
      await client.query(sql);
    }
  } finally {
    client.release();
  }
}

export function freshMockBankProvider(): MockBankProvider {
  return new MockBankProvider();
}
