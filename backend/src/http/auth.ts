import type { FastifyReply, FastifyRequest } from 'fastify';
import type { Db } from '../db.js';
import { queryOne } from '../db.js';
import type { TokenService, AccessTokenPayload } from '../services/tokens.js';

declare module 'fastify' {
  interface FastifyRequest {
    auth?: {
      accountId: string;
      sessionId: string;
      deviceId: string;
      scope: string;
    };
  }
}

/**
 * Verifies the Bearer Ed25519 JWT AND (when `db` is supplied) enforces
 * immediate server-side revocation: rejects tokens whose backing session was
 * revoked/expired or whose account is closed/locked.
 */
export function requireAuth(tokens: TokenService, db?: Db) {
  return async function (request: FastifyRequest, reply: FastifyReply): Promise<void> {
    const header = request.headers.authorization;
    if (!header || !header.toLowerCase().startsWith('bearer ')) {
      await reply.code(401).send({ error: 'unauthenticated', message: 'Missing bearer token' });
      return reply;
    }
    const token = header.slice(7).trim();
    try {
      const payload = (await tokens.verifyAccess(token)) as AccessTokenPayload;
      if (db) {
        const live = await queryOne<{ revoked_at: Date | null; expires_at: Date; status: string }>(
          db,
          `select s.revoked_at, s.expires_at, a.status
             from sessions s
             join accounts a on a.id = s.account_id
            where s.id = $1 and s.account_id = $2`,
          [payload.sid, payload.sub],
        );
        if (
          !live ||
          live.revoked_at !== null ||
          live.expires_at.getTime() < Date.now() ||
          live.status !== 'active'
        ) {
          await reply.code(401).send({ error: 'session_revoked', message: 'Session is no longer active' });
          return reply;
        }
      }
      request.auth = {
        accountId: payload.sub,
        sessionId: payload.sid,
        deviceId: payload.did,
        scope: payload.scope,
      };
    } catch {
      await reply.code(401).send({ error: 'unauthenticated', message: 'Invalid token' });
      return reply;
    }
  };
}
