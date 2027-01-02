import { createHash, randomUUID, timingSafeEqual } from 'node:crypto';
import {
  S3Client,
  HeadBucketCommand,
  CreateBucketCommand,
  PutObjectCommand,
  GetObjectCommand,
  DeleteObjectCommand,
} from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import type { AppConfig } from '../config.js';
import type { Db } from '../db.js';
import { queryMany, queryOne } from '../db.js';
import type { AuditService } from './audit.js';
import type { VirusScanner } from './virus_scanner.js';

export class AttachmentRejectedError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'AttachmentRejectedError';
  }
}

/**
 * Mediates attachment uploads and downloads through S3-compatible object
 * storage. The server never sees the plaintext bytes — the client encrypts
 * them before uploading. We hand back signed URLs, verify the SHA-256 the
 * client declares at commit time, and enforce per-account quotas.
 */
export class AttachmentService {
  private readonly s3: S3Client;
  private readonly bucket: string;

  constructor(
    private readonly db: Db,
    config: AppConfig,
    private readonly audit: AuditService,
    private readonly scanner: VirusScanner,
  ) {
    this.bucket = config.S3_BUCKET;
    this.s3 = new S3Client({
      region: config.S3_REGION,
      endpoint: config.S3_ENDPOINT,
      forcePathStyle: Boolean(config.S3_ENDPOINT),
      credentials: config.S3_ACCESS_KEY && config.S3_SECRET_KEY
        ? {
            accessKeyId: config.S3_ACCESS_KEY,
            secretAccessKey: config.S3_SECRET_KEY,
          }
        : undefined,
    });
  }

  /** Ensures the bucket exists. Call once at boot. */
  async ensureBucket(): Promise<void> {
    try {
      await this.s3.send(new HeadBucketCommand({ Bucket: this.bucket }));
    } catch {
      await this.s3.send(new CreateBucketCommand({ Bucket: this.bucket }));
    }
  }

  /** Issues a presigned PUT URL. The client hands back the SHA-256 and
   *  size in [commit] after the upload completes. */
  async presignUpload(input: {
    accountId: string;
    sizeBytes: number;
    sha256: Buffer;
    mimeType?: string;
  }): Promise<{ attachmentId: string; uploadUrl: string; bucketKey: string }> {
    if (input.sizeBytes <= 0) throw new Error('size_bytes must be positive');
    if (input.sizeBytes > 25 * 1024 * 1024) throw new Error('attachment exceeds 25 MB cap');
    const quota = await this.currentQuota(input.accountId);
    const quotaCap = await this.quotaBytesForAccount(input.accountId);
    if (quota + input.sizeBytes > quotaCap) {
      throw new Error('attachment quota exceeded');
    }
    const attachmentId = randomUUID();
    const bucketKey = `accounts/${input.accountId}/${attachmentId}.bin`;
    await this.db.query(
      `insert into attachment_blobs (id, account_id, bucket_key, size_bytes, sha256, mime_type)
       values ($1, $2, $3, $4, $5, $6)`,
      [attachmentId, input.accountId, bucketKey, input.sizeBytes, input.sha256, input.mimeType ?? null],
    );
    const url = await getSignedUrl(
      this.s3,
      new PutObjectCommand({
        Bucket: this.bucket,
        Key: bucketKey,
        ContentType: input.mimeType ?? 'application/octet-stream',
        ContentLength: input.sizeBytes,
      }),
      { expiresIn: 300 },
    );
    return { attachmentId, uploadUrl: url, bucketKey };
  }

  /** Confirms a completed upload. Fetches the ciphertext back from S3 so the
   *  configured VirusScanner can look at the raw bytes before we expose the
   *  attachment to the account's library. The scanner usually sees only
   *  encrypted payloads (and therefore matches nothing), but attachments
   *  uploaded on legacy clients without a passphrase are still useful to
   *  guard against. */
  async commit(accountId: string, attachmentId: string): Promise<void> {
    const row = await queryOne<{ bucket_key: string; size_bytes: string; sha256: Buffer }>(
      this.db,
      `select bucket_key, size_bytes, sha256 from attachment_blobs
         where id = $1 and account_id = $2 and uploaded_at is null`,
      [attachmentId, accountId],
    );
    if (!row) throw new Error('attachment not found or already committed');
    const declaredSize = Number(row.size_bytes);
    const needsBytesForScan = this.scanner.constructor.name !== 'NoopVirusScanner';
    const { actualSize, actualSha, bytes } = await this.streamVerify(
      row.bucket_key,
      needsBytesForScan,
    );

    const sizeMatches = actualSize === declaredSize;
    const shaMatches =
      row.sha256.length === actualSha.length && timingSafeEqual(actualSha, row.sha256);
    if (!sizeMatches || !shaMatches) {
      await this.s3.send(new DeleteObjectCommand({ Bucket: this.bucket, Key: row.bucket_key })).catch(() => undefined);
      await this.db.query(
        `delete from attachment_blobs where id = $1 and account_id = $2`,
        [attachmentId, accountId],
      );
      await this.audit.record({
        accountId,
        actor: { kind: 'service', id: 'attachment-verifier' },
        action: 'attachment.rejected',
        resource: `attachment:${attachmentId}`,
        context: { reason: !sizeMatches ? 'size_mismatch' : 'sha256_mismatch' },
      });
      throw new AttachmentRejectedError(
        !sizeMatches
          ? `attachment size mismatch: declared ${declaredSize}, uploaded ${actualSize}`
          : 'attachment SHA-256 digest mismatch',
      );
    }

    const scan = await this.scanner.scan(bytes ?? Buffer.alloc(0));
    if (!scan.clean) {
      await this.s3.send(new DeleteObjectCommand({ Bucket: this.bucket, Key: row.bucket_key }));
      await this.db.query(
        `delete from attachment_blobs where id = $1 and account_id = $2`,
        [attachmentId, accountId],
      );
      await this.audit.record({
        accountId,
        actor: { kind: 'service', id: 'virus-scanner' },
        action: 'attachment.rejected',
        resource: `attachment:${attachmentId}`,
        context: { scanner: scan.scanner, signature: scan.signature ?? 'unknown' },
      });
      throw new AttachmentRejectedError(
        `attachment rejected by scanner: ${scan.signature ?? 'threat detected'}`,
      );
    }
    const result = await this.db.query(
      `update attachment_blobs set uploaded_at = now()
         where id = $1 and account_id = $2 and uploaded_at is null`,
      [attachmentId, accountId],
    );
    if (result.rowCount === 0) throw new Error('attachment not found or already committed');
    await this.audit.record({
      accountId,
      actor: { kind: 'user', id: accountId },
      action: 'attachment.uploaded',
      resource: `attachment:${attachmentId}`,
      context: { scanner: scan.scanner },
    });
  }

  /** Garbage-collects abandoned presigned uploads older than [maxAgeMinutes]. */
  async purgeExpiredUncommitted(maxAgeMinutes = 30): Promise<number> {
    const stale = await queryMany<{ id: string; bucket_key: string }>(
      this.db,
      `select id, bucket_key from attachment_blobs
        where uploaded_at is null and created_at < now() - ($1 || ' minutes')::interval`,
      [String(maxAgeMinutes)],
    );
    for (const row of stale) {
      await this.s3.send(new DeleteObjectCommand({ Bucket: this.bucket, Key: row.bucket_key })).catch(() => undefined);
      await this.db.query('delete from attachment_blobs where id = $1 and uploaded_at is null', [row.id]);
    }
    return stale.length;
  }

  private async streamVerify(
    bucketKey: string,
    collectBytes: boolean,
  ): Promise<{ actualSize: number; actualSha: Buffer; bytes?: Buffer }> {
    const response = await this.s3.send(
      new GetObjectCommand({ Bucket: this.bucket, Key: bucketKey }),
    );
    const body = response.Body as unknown as AsyncIterable<Uint8Array> | undefined;
    if (!body) throw new Error('attachment stream not returned');
    const hash = createHash('sha256');
    let actualSize = 0;
    const chunks: Buffer[] = [];
    for await (const chunk of body) {
      const buf = Buffer.from(chunk);
      actualSize += buf.length;
      hash.update(buf);
      if (collectBytes) chunks.push(buf);
    }
    return {
      actualSize,
      actualSha: hash.digest(),
      ...(collectBytes ? { bytes: Buffer.concat(chunks) } : {}),
    };
  }

  /** Issues a presigned GET URL for a committed attachment. */
  async presignDownload(accountId: string, attachmentId: string): Promise<{ downloadUrl: string }> {
    const row = await queryOne<{ bucket_key: string; uploaded_at: Date | null }>(
      this.db,
      'select bucket_key, uploaded_at from attachment_blobs where id = $1 and account_id = $2',
      [attachmentId, accountId],
    );
    if (!row) throw new Error('attachment not found');
    if (!row.uploaded_at) throw new Error('attachment not yet uploaded');
    const url = await getSignedUrl(
      this.s3,
      new GetObjectCommand({ Bucket: this.bucket, Key: row.bucket_key }),
      { expiresIn: 300 },
    );
    return { downloadUrl: url };
  }

  async delete(accountId: string, attachmentId: string): Promise<void> {
    const row = await queryOne<{ bucket_key: string }>(
      this.db,
      'select bucket_key from attachment_blobs where id = $1 and account_id = $2',
      [attachmentId, accountId],
    );
    if (!row) return;
    await this.s3.send(new DeleteObjectCommand({ Bucket: this.bucket, Key: row.bucket_key }));
    await this.db.query(
      'delete from attachment_blobs where id = $1 and account_id = $2',
      [attachmentId, accountId],
    );
    await this.audit.record({
      accountId,
      actor: { kind: 'user', id: accountId },
      action: 'attachment.deleted',
      resource: `attachment:${attachmentId}`,
    });
  }

  private async currentQuota(accountId: string): Promise<number> {
    // Include recent in-flight presigns (last 15 min) alongside committed rows
    // so concurrent presign requests cannot bypass the account quota cap.
    const row = await queryOne<{ total: string }>(
      this.db,
      `select coalesce(sum(size_bytes), 0)::bigint::text as total
         from attachment_blobs
         where account_id = $1
           and (uploaded_at is not null or created_at > now() - interval '15 minutes')`,
      [accountId],
    );
    return Number(row?.total ?? 0);
  }

  /**
   * Quota per tier (matches subscriptions CHECK constraint):
   *   free     →  100 MB
   *   heritage →    2 GB
   *   family   →   10 GB
   */
  private async quotaBytesForAccount(accountId: string): Promise<number> {
    const row = await queryOne<{ tier: string; status: string }>(
      this.db,
      `select tier, status from subscriptions where account_id = $1`,
      [accountId],
    );
    if (!row || (row.status !== 'active' && row.status !== 'trialing')) {
      return 100 * 1024 * 1024;
    }
    switch (row.tier) {
      case 'family':
      case 'legacy':
        return 10 * 1024 * 1024 * 1024;
      case 'heritage':
        return 2 * 1024 * 1024 * 1024;
      default:
        return 100 * 1024 * 1024;
    }
  }
}
