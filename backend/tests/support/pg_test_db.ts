import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdtempSync, readdirSync, rmSync } from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import pg from 'pg';

export interface EphemeralPostgres {
  connectionUri: string;
  stop: () => Promise<void>;
}

/**
 * Starts an isolated PostgreSQL database for a test file without Docker.
 *
 * 1. If `TEST_DATABASE_URL` is set, creates an isolated temporary database on
 *    that PostgreSQL server and drops it on `stop()`.
 * 2. Otherwise, launches an ephemeral native PostgreSQL instance via `initdb`
 *    + `pg_ctl` in a temporary directory on a free loopback port and removes
 *    it on `stop()`.
 */
export async function startEphemeralPostgres(): Promise<EphemeralPostgres> {
  const externalUrl = process.env['TEST_DATABASE_URL'];
  if (externalUrl && externalUrl.trim().length > 0) {
    return createDatabaseOnExistingServer(externalUrl.trim());
  }
  return startNativeCluster();
}

async function createDatabaseOnExistingServer(adminUrl: string): Promise<EphemeralPostgres> {
  const dbName = `lonyogang_test_${randomBytes(6).toString('hex')}`;
  const adminPool = new pg.Pool({ connectionString: adminUrl });
  try {
    await adminPool.query(`CREATE DATABASE "${dbName}"`);
  } finally {
    await adminPool.end();
  }

  const parsed = new URL(adminUrl);
  parsed.pathname = `/${dbName}`;
  const connectionUri = parsed.toString();

  return {
    connectionUri,
    stop: async () => {
      const cleanupPool = new pg.Pool({ connectionString: adminUrl });
      try {
        await cleanupPool.query(`DROP DATABASE IF EXISTS "${dbName}" WITH (FORCE)`);
      } finally {
        await cleanupPool.end();
      }
    },
  };
}

async function startNativeCluster(): Promise<EphemeralPostgres> {
  const binDir = findPostgresBinDir();
  const initdb = binDir ? path.join(binDir, 'initdb') : 'initdb';
  const pgCtl = binDir ? path.join(binDir, 'pg_ctl') : 'pg_ctl';
  const dataDir = mkdtempSync(path.join(os.tmpdir(), 'lonyogang-pg-'));
  const port = await getFreePort();
  const user = 'postgres';

  try {
    execFileSync(
      initdb,
      ['-D', dataDir, '-U', user, '-A', 'trust', '--encoding=UTF8', '--locale=C', '--no-instructions'],
      { stdio: 'pipe' },
    );
    execFileSync(
      pgCtl,
      [
        '-D',
        dataDir,
        '-l',
        path.join(dataDir, 'pg.log'),
        '-o',
        `-p ${port} -h 127.0.0.1 -k "${dataDir}" -F -c max_connections=200 -c shared_buffers=32MB -c fsync=off -c synchronous_commit=off -c full_page_writes=off`,
        'start',
        '-w',
      ],
      { stdio: 'pipe' },
    );

    const adminPool = new pg.Pool({
      connectionString: `postgres://${user}@127.0.0.1:${port}/postgres`,
    });
    try {
      await adminPool.query('CREATE DATABASE lonyogang');
    } finally {
      await adminPool.end();
    }
  } catch (err) {
    try {
      execFileSync(pgCtl, ['-D', dataDir, '-m', 'immediate', 'stop', '-w'], { stdio: 'pipe' });
    } catch {
      // Ignore if cluster never started.
    }
    rmSync(dataDir, { recursive: true, force: true });
    throw err;
  }

  return {
    connectionUri: `postgres://${user}@127.0.0.1:${port}/lonyogang`,
    stop: async () => {
      try {
        execFileSync(pgCtl, ['-D', dataDir, '-m', 'immediate', 'stop', '-w'], { stdio: 'pipe' });
      } finally {
        rmSync(dataDir, { recursive: true, force: true });
      }
    },
  };
}

function findPostgresBinDir(): string | null {
  // Check PATH first.
  const pathDirs = (process.env['PATH'] ?? '').split(path.delimiter).filter(Boolean);
  for (const dir of pathDirs) {
    if (existsSync(path.join(dir, 'initdb')) && existsSync(path.join(dir, 'pg_ctl'))) {
      return dir;
    }
  }

  // Common native PostgreSQL install paths on macOS & Linux.
  const candidateRoots = [
    '/Library/PostgreSQL',
    '/opt/homebrew/opt',
    '/usr/local/opt',
    '/usr/lib/postgresql',
  ];
  for (const root of candidateRoots) {
    if (!existsSync(root)) continue;
    const entries = readdirSync(root).sort().reverse();
    for (const entry of entries) {
      const bin = path.join(root, entry, 'bin');
      if (existsSync(path.join(bin, 'initdb')) && existsSync(path.join(bin, 'pg_ctl'))) {
        return bin;
      }
    }
  }
  return null;
}

function getFreePort(): Promise<number> {
  return new Promise((resolve, reject) => {
    const server = net.createServer();
    server.unref();
    server.on('error', reject);
    server.listen(0, '127.0.0.1', () => {
      const addr = server.address();
      if (!addr || typeof addr === 'string') {
        server.close(() => reject(new Error('Could not allocate ephemeral TCP port')));
        return;
      }
      const { port } = addr;
      server.close(() => resolve(port));
    });
  });
}
