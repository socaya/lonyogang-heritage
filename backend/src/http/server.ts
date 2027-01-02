import { timingSafeEqual } from 'node:crypto';
import Fastify from 'fastify';
import cors from '@fastify/cors';
import helmet from '@fastify/helmet';
import sensible from '@fastify/sensible';
import rateLimit from '@fastify/rate-limit';
import { ZodError } from 'zod';
import type { AppConfig } from '../config.js';
import type { Db } from '../db.js';
import type { KeyStore } from '../services/keystore.js';
import { IdentityService } from '../services/identity.js';
import { AuditService } from '../services/audit.js';
import { PasskeyService } from '../services/passkeys.js';
import { SyncService } from '../services/sync.js';
import { AttachmentService } from '../services/attachments.js';
import { FxService, pickProvider, MockFxProvider } from '../services/fx.js';
import { RecoveryService } from '../services/recovery.js';
import { AggregationService, MockBankProvider, StanbicProvider, MtnMomoProvider } from '../services/aggregation.js';
import { PaymentsService } from '../services/payments.js';
import { PushService, ConsolePushTransport, FcmTransport, ApnsTransport } from '../services/push.js';
import {
  AfricasTalkingSmsDispatcher,
  CompositeOtpDispatcher,
  ConsoleOtpDispatcher,
  SmtpOtpDispatcher,
  type OtpDispatcher,
} from '../services/otp_dispatcher.js';
import { ClamAvScanner, NoopVirusScanner, type VirusScanner } from '../services/virus_scanner.js';
import {
  InMemoryNotary,
  OpenTimestampsNotary,
  TransparencyService,
  type TransparencyNotary,
} from '../services/transparency.js';
import { AccountService } from '../services/account.js';
import { ResourcesService } from '../services/resources.js';
import { registerIdentityRoutes } from './routes/identity.js';
import { registerSyncRoutes } from './routes/sync.js';
import { registerMiscRoutes } from './routes/misc.js';
import { registerResourceRoutes } from './routes/resources.js';
import { buildOpenApi } from './openapi.js';
import { HeadBucketCommand } from '@aws-sdk/client-s3';

export interface ServerDependencies {
  db?: Db;
  identity: IdentityService;
  audit: AuditService;
  passkeys: PasskeyService;
  sync: SyncService;
  attachments: AttachmentService;
  fx: FxService;
  recovery: RecoveryService;
  aggregation: AggregationService;
  payments: PaymentsService;
  push: PushService;
  virusScanner: VirusScanner;
  transparency: TransparencyService;
  account: AccountService;
  resources: ResourcesService;
}

export interface AssembleOverrides {
  otpDispatcher?: OtpDispatcher;
  virusScanner?: VirusScanner;
  notary?: TransparencyNotary;
}

export function assembleServices(
  config: AppConfig,
  db: Db,
  kms: KeyStore,
  overrides: AssembleOverrides = {},
): ServerDependencies {
  const audit = new AuditService(db);
  const otpDispatcher = overrides.otpDispatcher ?? defaultOtpDispatcher(config);
  const virusScanner = overrides.virusScanner ?? defaultVirusScanner(config);
  const notary = overrides.notary ?? defaultNotary(config);
  const identity = new IdentityService(db, config, kms, audit, otpDispatcher);
  const passkeys = new PasskeyService(db, config, audit);
  const sync = new SyncService(db, audit);
  const attachments = new AttachmentService(db, config, audit, virusScanner);
  const transparency = new TransparencyService(db, audit, notary);
  const account = new AccountService(db, audit, attachments);
  const resources = new ResourcesService(db, audit);
  const fx = new FxService(
    db,
    config.NODE_ENV === 'test' ? new MockFxProvider() : pickProvider(config),
    config,
  );
  const recovery = new RecoveryService(db, kms, audit);
  const aggregation = new AggregationService(db, kms, audit);
  if (config.NODE_ENV !== 'production') {
    aggregation.register(new MockBankProvider());
  }
  aggregation.register(new StanbicProvider(config.STANBIC_BASE_URL));
  aggregation.register(
    new MtnMomoProvider(
      config.MOMO_BASE_URL,
      config.MOMO_SUBSCRIPTION_KEY ?? '',
      config.MOMO_TARGET_ENV,
    ),
  );
  const payments = new PaymentsService(db, config, audit);
  const push = new PushService(db, audit);
  if (config.FCM_PROJECT_ID && config.FCM_SERVICE_ACCOUNT_JSON) {
    push.register(new FcmTransport(config.FCM_PROJECT_ID, config.FCM_SERVICE_ACCOUNT_JSON));
  } else if (config.NODE_ENV !== 'production') {
    push.register(new ConsolePushTransport('fcm'));
  }
  if (config.APNS_TEAM_ID && config.APNS_KEY_ID && config.APNS_PRIVATE_KEY_PEM) {
    push.register(
      new ApnsTransport(
        config.APNS_TEAM_ID,
        config.APNS_KEY_ID,
        config.APNS_PRIVATE_KEY_PEM,
        config.APNS_BUNDLE_ID,
      ),
    );
  } else if (config.NODE_ENV !== 'production') {
    push.register(new ConsolePushTransport('apns'));
  }
  return {
    db,
    identity,
    audit,
    passkeys,
    sync,
    attachments,
    fx,
    recovery,
    aggregation,
    payments,
    push,
    virusScanner,
    transparency,
    account,
    resources,
  };
}

function defaultVirusScanner(config: AppConfig): VirusScanner {
  if (config.CLAMAV_HOST) {
    return new ClamAvScanner({
      host: config.CLAMAV_HOST,
      port: config.CLAMAV_PORT,
    });
  }
  return new NoopVirusScanner();
}

function defaultNotary(config: AppConfig): TransparencyNotary {
  if (config.TRANSPARENCY_NOTARY === 'opentimestamps') return new OpenTimestampsNotary();
  return new InMemoryNotary();
}

function defaultOtpDispatcher(config: AppConfig): OtpDispatcher {
  const children: { email?: OtpDispatcher; sms?: OtpDispatcher } = {};
  if (config.SMTP_HOST && config.SMTP_FROM) {
    children.email = new SmtpOtpDispatcher({
      host: config.SMTP_HOST,
      port: config.SMTP_PORT,
      user: config.SMTP_USER,
      pass: config.SMTP_PASS,
      secure: config.SMTP_SECURE,
      from: config.SMTP_FROM,
    });
  }
  if (config.AFRICASTALKING_API_KEY && config.AFRICASTALKING_USERNAME) {
    children.sms = new AfricasTalkingSmsDispatcher({
      username: config.AFRICASTALKING_USERNAME,
      apiKey: config.AFRICASTALKING_API_KEY,
      senderId: config.AFRICASTALKING_SENDER_ID,
    });
  }
  if (!children.email && !children.sms) {
    if (config.NODE_ENV === 'production') {
      throw new Error('Production requires SMTP or Africa\'s Talking OTP dispatcher configuration');
    }
    return new ConsoleOtpDispatcher();
  }
  return new CompositeOtpDispatcher(children);
}

function parseCorsOrigin(config: AppConfig): boolean | string[] {
  if (config.CORS_ORIGINS && config.CORS_ORIGINS.trim().length > 0) {
    return config.CORS_ORIGINS.split(',')
      .map((s) => s.trim())
      .filter((s) => s.length > 0);
  }
  return config.NODE_ENV === 'production' ? false : true;
}

export async function buildServer(
  config: AppConfig,
  deps: ServerDependencies,
  options: { db?: Db; kms?: KeyStore } = {},
) {
  const db = options.db ?? deps.db;
  const app = Fastify({
    logger: {
      level: config.LOG_LEVEL,
      redact: {
        paths: [
          'req.headers.authorization',
          'req.headers.cookie',
          'req.headers["x-ops-token"]',
          'req.headers["verif-hash"]',
          'req.headers["stripe-signature"]',
          '*.password',
          '*.password_hash',
          '*.totp_secret',
          '*.refresh_token',
          '*.refreshToken',
          '*.access_token',
          '*.accessToken',
          '*.wrapped_content_key',
          '*.wrappedContentKey',
          '*.recoveryWrappedKey',
          '*.printableShare',
          '*.serverShare',
          '*.wrapKey',
          '*.providerToken',
          '*.code',
          '*.token',
        ],
        censor: '[redacted]',
      },
    },
    disableRequestLogging: config.NODE_ENV === 'test',
    bodyLimit: 2 * 1024 * 1024,
    trustProxy: config.TRUST_PROXY ?? (config.NODE_ENV === 'production' ? 1 : true),
  });

  const liveRoutes = new Set<string>();
  app.addHook('onRoute', (routeOptions) => {
    if (routeOptions.url && routeOptions.url !== '*') {
      liveRoutes.add(routeOptions.url);
    }
  });
  (app as unknown as { liveRoutes: Set<string> }).liveRoutes = liveRoutes;

  // Keep raw JSON bytes for Stripe webhook HMAC verification.
  app.addContentTypeParser(
    'application/json',
    { parseAs: 'buffer' },
    (req, body, done) => {
      const buf = body as Buffer;
      (req as unknown as { rawBody: string }).rawBody = buf.toString('utf8');
      try {
        done(null, buf.length === 0 ? undefined : JSON.parse(buf.toString('utf8')));
      } catch (err) {
        done(err as Error);
      }
    },
  );

  await app.register(helmet, { global: true });
  await app.register(cors, {
    origin: parseCorsOrigin(config),
    credentials: true,
  });
  await app.register(sensible);
  await app.register(rateLimit, {
    global: true,
    max: 180,
    timeWindow: '1 minute',
    allowList: [],
    // Cryptographically verify Bearer JWT if present so authenticated users
    // behind shared mobile carrier CGNAT get independent per-account buckets,
    // while invalid/randomized headers fall back to IP bucketing.
    keyGenerator: async (req) => {
      if (req.auth?.accountId) return `acct:${req.auth.accountId}`;
      const authHeader = req.headers.authorization;
      if (authHeader && authHeader.startsWith('Bearer ')) {
        try {
          const claims = await deps.identity.tokens.verifyAccess(authHeader.slice(7));
          if (claims.sub) return `acct:${claims.sub}`;
        } catch {
          // Invalid/expired token — fall back to IP bucket.
        }
      }
      return `ip:${req.ip}`;
    },
  });

  (app as unknown as { opsSecret?: string }).opsSecret = config.OPS_SHARED_SECRET;

  // Lightweight liveness + DB probe safe for unauthenticated load balancers.
  app.get('/healthz', async (_req, reply) => {
    const checks: Record<string, { status: 'ok' | 'degraded' | 'fail'; latencyMs: number; error?: string }> = {};
    const start = (): [bigint] => [process.hrtime.bigint()];
    const stop = (t: [bigint]) => Number(process.hrtime.bigint() - t[0]) / 1_000_000;

    const dbTimer = start();
    try {
      if (!db) throw new Error('no db configured');
      await db.query('select 1');
      checks['database'] = { status: 'ok', latencyMs: stop(dbTimer) };
    } catch (err) {
      checks['database'] = {
        status: 'fail',
        latencyMs: stop(dbTimer),
        ...(config.NODE_ENV !== 'production' ? { error: (err as Error).message } : {}),
      };
    }

    const overall: 'ok' | 'fail' = checks['database']!.status === 'fail' ? 'fail' : 'ok';
    await reply.code(overall === 'fail' ? 503 : 200).send({
      status: overall,
      version: '0.5.0-dev',
      dpoContact: 'privacy@lonyogang.com',
      checks,
    });
  });

  let lastKmsOkAt = 0;

  // Deep readiness check (DB + KMS + S3). Protected by x-ops-token in production
  // or whenever OPS_SHARED_SECRET is configured.
  app.get('/healthz/ready', async (req, reply) => {
    if (config.NODE_ENV === 'production' && !config.OPS_SHARED_SECRET) {
      return reply.code(503).send({ error: 'ops_not_configured' });
    }
    if (config.OPS_SHARED_SECRET) {
      const presented = String(req.headers['x-ops-token'] ?? '');
      const expected = Buffer.from(config.OPS_SHARED_SECRET, 'utf8');
      const supplied = Buffer.from(presented, 'utf8');
      if (expected.length !== supplied.length || !timingSafeEqual(expected, supplied)) {
        return reply.code(401).send({ error: 'unauthorized' });
      }
    }
    const checks: Record<string, { status: 'ok' | 'degraded' | 'fail'; latencyMs: number; error?: string }> = {};
    const start = (): [bigint] => [process.hrtime.bigint()];
    const stop = (t: [bigint]) => Number(process.hrtime.bigint() - t[0]) / 1_000_000;

    const dbTimer = start();
    try {
      if (!db) throw new Error('no db configured');
      await db.query('select 1');
      checks['database'] = { status: 'ok', latencyMs: stop(dbTimer) };
    } catch (err) {
      checks['database'] = { status: 'fail', latencyMs: stop(dbTimer), error: (err as Error).message };
    }

    const kmsTimer = start();
    try {
      if (!options.kms) throw new Error('no kms configured');
      // Cache KMS probe for 60s to avoid unnecessary AWS KMS API charges/throttling.
      if (Date.now() - lastKmsOkAt > 60_000) {
        const probe = await options.kms.seal(Buffer.from('healthcheck'));
        await options.kms.unseal(probe);
        lastKmsOkAt = Date.now();
      }
      checks['kms'] = { status: 'ok', latencyMs: stop(kmsTimer) };
    } catch (err) {
      checks['kms'] = { status: 'degraded', latencyMs: stop(kmsTimer), error: (err as Error).message };
    }

    const s3Timer = start();
    try {
      await (deps.attachments as unknown as { s3: { send: (c: unknown) => Promise<unknown> } }).s3.send(
        new HeadBucketCommand({ Bucket: config.S3_BUCKET }),
      );
      checks['objectStorage'] = { status: 'ok', latencyMs: stop(s3Timer) };
    } catch (err) {
      checks['objectStorage'] = { status: 'degraded', latencyMs: stop(s3Timer), error: (err as Error).message };
    }

    const statuses = Object.values(checks).map((c) => c.status);
    const overall: 'ok' | 'degraded' | 'fail' = statuses.includes('fail')
      ? 'fail'
      : statuses.includes('degraded')
        ? 'degraded'
        : 'ok';
    await reply.code(overall === 'fail' ? 503 : 200).send({
      status: overall,
      version: '0.5.0-dev',
      dpoContact: 'privacy@lonyogang.com',
      checks,
    });
  });

  app.get('/openapi.json', async () => buildOpenApi(config));

  await registerIdentityRoutes(app, { identity: deps.identity, passkeys: deps.passkeys, db });
  await registerSyncRoutes(app, {
    sync: deps.sync,
    attachments: deps.attachments,
    identity: deps.identity,
    db,
  });
  await registerMiscRoutes(app, { ...deps, db, config });
  await registerResourceRoutes(app, {
    identity: deps.identity,
    resources: deps.resources,
    db,
  });

  app.setErrorHandler(async (err, req, reply) => {
    if (err instanceof ZodError) {
      return reply.code(400).send({
        error: 'validation_error',
        message: 'Invalid request payload',
        issues: err.issues.map((i) => ({ path: i.path.join('.'), message: i.message })),
      });
    }
    const statusCode = (err as { statusCode?: number }).statusCode;
    if (typeof statusCode === 'number' && statusCode >= 400 && statusCode < 500) {
      return reply.code(statusCode).send({
        error: (err as { code?: string }).code ?? 'bad_request',
        message: err.message,
      });
    }
    req.log.error({ err }, 'unhandled request error');
    if (reply.sent) return;
    await reply.code(500).send({ error: 'internal', message: 'Something went wrong' });
  });

  return app;
}
