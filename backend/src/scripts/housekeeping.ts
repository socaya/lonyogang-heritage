import { loadConfig } from '../config.js';
import { createPool } from '../db.js';
import { createKeyStore } from '../services/keystore.js';
import { assembleServices } from '../http/server.js';

/**
 * Native scheduled housekeeping script (no Docker required).
 * Run hourly via systemd timer, Render/Railway Cron, or crontab:
 *   node dist/scripts/housekeeping.js
 */
async function main() {
  const config = loadConfig();
  const db = createPool(config);
  const kms = createKeyStore({
    provider: config.KMS_PROVIDER,
    localMasterKeyB64: config.KMS_MASTER_KEY_B64,
    awsKeyId: config.KMS_AWS_KEY_ID,
    awsRegion: config.KMS_AWS_REGION,
  });
  try {
    const services = assembleServices(config, db, kms);
    const uncommitted = await services.attachments.purgeExpiredUncommitted(30);
    const challenges = await services.passkeys.purgeExpiredChallenges();
    const pushTokens = await services.push.pruneInactiveTokens(90);
    const verifications = await db.query(
      `delete from account_verifications where expires_at < now() - interval '7 days'`,
    );
    const sessions = await db.query(
      `delete from sessions where expires_at < now() - interval '30 days' or revoked_at < now() - interval '30 days'`,
    );
    console.log(
      JSON.stringify({
        housekeeping: 'ok',
        uncommittedAttachmentsPurged: uncommitted,
        expiredChallengesPurged: challenges,
        inactivePushTokensPruned: pushTokens,
        expiredVerificationsPurged: verifications.rowCount ?? 0,
        expiredSessionsPurged: sessions.rowCount ?? 0,
      }),
    );
  } finally {
    await db.end();
  }
}

main().catch((err) => {
  console.error('Housekeeping failed:', err);
  process.exit(1);
});
