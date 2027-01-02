import { z } from 'zod';

const required = (name: string) =>
  z
    .string({ required_error: `${name} is required` })
    .min(1, `${name} cannot be empty`);

/** Explicit env-var boolean parser: avoids `z.coerce.boolean()` treating `"false"` as `true`. */
const envBool = (defaultValue: boolean) =>
  z.preprocess((v) => {
    if (v === undefined || v === null || v === '') return defaultValue;
    if (typeof v === 'boolean') return v;
    const s = String(v).trim().toLowerCase();
    if (s === 'true' || s === '1' || s === 'yes') return true;
    if (s === 'false' || s === '0' || s === 'no') return false;
    return v;
  }, z.boolean());

const schema = z
  .object({
    NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
    PORT: z.coerce.number().int().min(0).max(65535).default(8080),
    LOG_LEVEL: z.enum(['fatal', 'error', 'warn', 'info', 'debug', 'trace']).default('info'),

    DATABASE_URL: required('DATABASE_URL'),
    DB_SSL: envBool(false),

    JWT_PRIVATE_KEY_PEM: required('JWT_PRIVATE_KEY_PEM'),
    JWT_PUBLIC_KEY_PEM: required('JWT_PUBLIC_KEY_PEM'),
    JWT_ACCESS_TTL_SECONDS: z.coerce.number().int().positive().default(900),
    JWT_REFRESH_TTL_SECONDS: z.coerce.number().int().positive().default(2_592_000),

    PASSWORD_PEPPER: required('PASSWORD_PEPPER'),

    // Comma-separated allowed CORS origins for production (e.g. https://app.lonyogang.com).
    CORS_ORIGINS: z.string().optional(),
    TRUST_PROXY: z.preprocess((v) => {
      if (v === undefined || v === null || v === '') return undefined;
      if (typeof v === 'boolean' || typeof v === 'number') return v;
      const s = String(v).trim().toLowerCase();
      if (s === 'true') return true;
      if (s === 'false') return false;
      if (/^\d+$/.test(s)) return Number(s);
      return v;
    }, z.union([z.boolean(), z.number(), z.string()]).optional()),

    // WebAuthn relying party (RP_ORIGIN may be comma-separated for Web + Android + iOS).
    RP_ID: required('RP_ID'),
    RP_NAME: required('RP_NAME'),
    RP_ORIGIN: required('RP_ORIGIN'),

    S3_ENDPOINT: z.string().optional(),
    S3_REGION: z.string().default('us-east-1'),
    S3_ACCESS_KEY: z.string().optional(),
    S3_SECRET_KEY: z.string().optional(),
    S3_BUCKET: z.string().default('lonyogang-attachments'),

    KMS_MASTER_KEY_B64: z.string().optional(),
    KMS_PROVIDER: z.enum(['local', 'aws']).default('local'),
    KMS_AWS_KEY_ID: z.string().optional(),
    KMS_AWS_REGION: z.string().optional(),

    FX_PROVIDER: z.enum(['exchangerate_host', 'bou', 'mock']).default('exchangerate_host'),
    FX_API_KEY: z.string().optional(),
    FX_CACHE_TTL_SECONDS: z.coerce.number().int().positive().default(1800),

    STANBIC_BASE_URL: z.string().optional(),
    MOMO_BASE_URL: z.string().optional(),
    MOMO_SUBSCRIPTION_KEY: z.string().optional(),
    MOMO_TARGET_ENV: z.string().default('production'),

    FLUTTERWAVE_SECRET_HASH: z.string().optional(),
    STRIPE_WEBHOOK_SECRET: z.string().optional(),

    FCM_PROJECT_ID: z.string().optional(),
    FCM_SERVICE_ACCOUNT_JSON: z.string().optional(),
    APNS_TEAM_ID: z.string().optional(),
    APNS_KEY_ID: z.string().optional(),
    APNS_PRIVATE_KEY_PEM: z.string().optional(),
    APNS_BUNDLE_ID: z.string().default('com.lonyogang.heritage'),

    // Transactional email (SendGrid/SES/Mailgun/SMTP).
    SMTP_HOST: z.string().optional(),
    SMTP_PORT: z.coerce.number().int().positive().default(587),
    SMTP_USER: z.string().optional(),
    SMTP_PASS: z.string().optional(),
    SMTP_FROM: z.string().optional(),
    SMTP_SECURE: envBool(false),

    // Africa's Talking SMS gateway.
    AFRICASTALKING_USERNAME: z.string().optional(),
    AFRICASTALKING_API_KEY: z.string().optional(),
    AFRICASTALKING_SENDER_ID: z.string().optional(),

    // ClamAV TCP endpoint for attachment virus scanning.
    CLAMAV_HOST: z.string().optional(),
    CLAMAV_PORT: z.coerce.number().int().positive().default(3310),

    // Transparency anchor notary.
    TRANSPARENCY_NOTARY: z.enum(['in_memory', 'opentimestamps']).default('in_memory'),

    // Shared secret required by /ops/* and /healthz/ready endpoints.
    OPS_SHARED_SECRET: z.string().optional(),
  })
  .superRefine((data, ctx) => {
    if (data.KMS_PROVIDER === 'local' && (!data.KMS_MASTER_KEY_B64 || data.KMS_MASTER_KEY_B64.length === 0)) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['KMS_MASTER_KEY_B64'],
        message: 'KMS_MASTER_KEY_B64 is required when KMS_PROVIDER=local',
      });
    }
    if (data.KMS_PROVIDER === 'aws' && (!data.KMS_AWS_KEY_ID || data.KMS_AWS_KEY_ID.length === 0)) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['KMS_AWS_KEY_ID'],
        message: 'KMS_AWS_KEY_ID is required when KMS_PROVIDER=aws',
      });
    }
  });

export type AppConfig = z.infer<typeof schema>;

export function loadConfig(env: NodeJS.ProcessEnv = process.env): AppConfig {
  const parsed = schema.safeParse(env);
  if (!parsed.success) {
    const summary = parsed.error.errors.map((e) => `${e.path.join('.')}: ${e.message}`).join('\n');
    throw new Error(`Invalid configuration:\n${summary}`);
  }
  return parsed.data;
}
