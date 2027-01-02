import { loadConfig } from './config.js';
import { createPool } from './db.js';
import { createKeyStore } from './services/keystore.js';
import { assembleServices, buildServer } from './http/server.js';

async function main() {
  const config = loadConfig();
  if (config.NODE_ENV === 'production') {
    if (config.KMS_PROVIDER === 'local') {
      throw new Error('Refusing to boot NODE_ENV=production with KMS_PROVIDER=local');
    }
    if (!config.OPS_SHARED_SECRET || config.OPS_SHARED_SECRET.length < 16) {
      throw new Error('Refusing to boot NODE_ENV=production without a >=16-char OPS_SHARED_SECRET');
    }
    if (config.PASSWORD_PEPPER.length < 16 || config.PASSWORD_PEPPER === 'change-me-please') {
      throw new Error('Refusing to boot NODE_ENV=production with a weak PASSWORD_PEPPER');
    }
    if (config.FX_PROVIDER === 'mock') {
      throw new Error('Refusing to boot NODE_ENV=production with FX_PROVIDER=mock');
    }
    if (config.TRANSPARENCY_NOTARY === 'in_memory') {
      throw new Error('Refusing to boot NODE_ENV=production with TRANSPARENCY_NOTARY=in_memory');
    }
  }
  const db = createPool(config);
  const kms = createKeyStore({
    provider: config.KMS_PROVIDER,
    localMasterKeyB64: config.KMS_MASTER_KEY_B64,
    awsKeyId: config.KMS_AWS_KEY_ID,
    awsRegion: config.KMS_AWS_REGION,
  });
  const services = assembleServices(config, db, kms);
  await services.attachments.ensureBucket().catch((err) => {
    console.warn('S3 bucket pre-flight failed:', err);
  });
  const server = await buildServer(config, services, { db, kms });
  await server.listen({ port: config.PORT, host: '0.0.0.0' });

  let shuttingDown = false;
  const shutdown = async (signal: string) => {
    if (shuttingDown) return;
    shuttingDown = true;
    server.log.info({ signal }, 'shutting down gracefully');
    const forceExit = setTimeout(() => {
      server.log.error('graceful shutdown timed out; forcing exit');
      process.exit(1);
    }, 15_000);
    forceExit.unref();
    try {
      await server.close();
      await db.end();
      process.exit(0);
    } catch (err) {
      server.log.error({ err }, 'error during shutdown');
      process.exit(1);
    }
  };
  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
}

main().catch((err) => {
  console.error('Fatal boot error:', err);
  process.exit(1);
});
