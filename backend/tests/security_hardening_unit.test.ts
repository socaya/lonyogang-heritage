import { createHmac, generateKeyPairSync, verify as cryptoVerify } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { loadConfig } from '../src/config.js';
import { generateMasterKeyBase64 } from '../src/kms.js';
import { validateIntegrityAssertion } from '../src/services/sync.js';
import { PaymentsService } from '../src/services/payments.js';
import { FxService, MockFxProvider } from '../src/services/fx.js';
import { AwsKmsKeyStore } from '../src/services/keystore.js';
import type { Db } from '../src/db.js';
import type { AuditService } from '../src/services/audit.js';

function makeTestConfig(overrides: Record<string, string | undefined> = {}) {
  const { publicKey, privateKey } = generateKeyPairSync('ed25519');
  return loadConfig({
    NODE_ENV: 'test',
    DATABASE_URL: 'postgres://localhost/test',
    JWT_PRIVATE_KEY_PEM: privateKey.export({ format: 'pem', type: 'pkcs8' }).toString(),
    JWT_PUBLIC_KEY_PEM: publicKey.export({ format: 'pem', type: 'spki' }).toString(),
    PASSWORD_PEPPER: 'pepper-123',
    RP_ID: 'localhost',
    RP_NAME: 'Test',
    RP_ORIGIN: 'http://localhost',
    KMS_MASTER_KEY_B64: generateMasterKeyBase64(),
    STRIPE_WEBHOOK_SECRET: 'whsec_test_secret',
    FLUTTERWAVE_SECRET_HASH: 'flw_secret',
    ...overrides,
  } as NodeJS.ProcessEnv);
}

describe('Backend hardening unit checks (no Docker required)', () => {
  it('parses SMTP_SECURE="false" as boolean false', () => {
    const cfg = makeTestConfig({ SMTP_SECURE: 'false' });
    expect(cfg.SMTP_SECURE).toBe(false);
    const cfgTrue = makeTestConfig({ SMTP_SECURE: 'true' });
    expect(cfgTrue.SMTP_SECURE).toBe(true);
  });

  it('allows KMS_PROVIDER=aws without KMS_MASTER_KEY_B64', () => {
    const cfg = makeTestConfig({
      KMS_PROVIDER: 'aws',
      KMS_AWS_KEY_ID: 'arn:aws:kms:af-south-1:123456789012:key/abc',
      KMS_MASTER_KEY_B64: undefined,
    });
    expect(cfg.KMS_PROVIDER).toBe('aws');
  });

  it('enforces Stripe replay tolerance and keys idempotency on event id (evt_...)', () => {
    const cfg = makeTestConfig();
    const svc = new PaymentsService({} as Db, cfg, {} as AuditService);

    const rawBody = JSON.stringify({
      id: 'evt_12345',
      type: 'customer.subscription.deleted',
      data: {
        object: {
          id: 'sub_same_subscription',
          status: 'canceled',
          metadata: { account_id: 'acct-1', tier: 'family' },
        },
      },
    });
    const freshTs = Math.floor(Date.now() / 1000);
    const freshSig = createHmac('sha256', cfg.STRIPE_WEBHOOK_SECRET!)
      .update(`${freshTs}.${rawBody}`)
      .digest('hex');
    expect(svc.verifyStripeSignature(rawBody, `t=${freshTs},v1=${freshSig}`)).toBe(true);

    // 10-minute old signature must be rejected (replay window).
    const oldTs = freshTs - 600;
    const oldSig = createHmac('sha256', cfg.STRIPE_WEBHOOK_SECRET!)
      .update(`${oldTs}.${rawBody}`)
      .digest('hex');
    expect(svc.verifyStripeSignature(rawBody, `t=${oldTs},v1=${oldSig}`)).toBe(false);

    const parsed = svc.parseStripePayload(JSON.parse(rawBody));
    expect(parsed).not.toBeNull();
    expect(parsed!.externalRef).toBe('evt_12345');
    expect(parsed!.tier).toBe('family');
    expect(parsed!.status).toBe('canceled');
  });

  it('validates integrity assertions for expense, fx_rate, and target_weights', () => {
    expect(() => validateIntegrityAssertion('expense', { amount_ugx: -5 })).toThrow();
    expect(() => validateIntegrityAssertion('expense', { amount_ugx: 12.5 })).toThrow();
    expect(() => validateIntegrityAssertion('expense', { amount_ugx: 5000 })).not.toThrow();
    expect(() => validateIntegrityAssertion('fx_rate', { ugx_per_unit: 0 })).toThrow();
    expect(() => validateIntegrityAssertion('target_weights', { combined_bps: 10001 })).toThrow();
    expect(() => validateIntegrityAssertion('target_weights', { combined_bps: 10000 })).not.toThrow();
  });

  it('signs FX rates with Ed25519 key verifiable by JWT_PUBLIC_KEY_PEM', async () => {
    const cfg = makeTestConfig();
    const provider = new MockFxProvider();
    const fx = new FxService({} as Db, provider, cfg);
    const rates = await provider.fetchRates(['USD', 'TZS'], new Date('2026-11-01'));
    expect(rates.find((r) => r.currency === 'TZS')?.ugxPerUnitMicros).toBe(1_450_000);
    const sig = fx.signRates(rates);
    const canonical = JSON.stringify(
      rates.map((r) => ({
        currency: r.currency,
        asOf: r.asOf,
        ugxPerUnit: r.ugxPerUnit,
        ugxPerUnitMicros: r.ugxPerUnitMicros ?? null,
        source: r.source,
      })),
    );
    const ok = cryptoVerify(
      null,
      Buffer.from(canonical, 'utf8'),
      cfg.JWT_PUBLIC_KEY_PEM,
      Buffer.from(sig, 'base64url'),
    );
    expect(ok).toBe(true);
  });

  it('rejects oversized AAD (>255 bytes) in AwsKmsKeyStore frame encoding', async () => {
    const fakeKmsClient = {
      send: async () => ({
        Plaintext: Buffer.alloc(32, 7),
        CiphertextBlob: Buffer.from('wrapped-key'),
      }),
    };
    const ks = new AwsKmsKeyStore('arn:aws:kms:test', {
      client: fakeKmsClient as never,
    });
    await expect(ks.seal(Buffer.from('hi'), Buffer.alloc(300, 1))).rejects.toThrow(/255/);
  });
});
