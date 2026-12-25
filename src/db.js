import pg from 'pg';
import { readdir, readFile } from 'node:fs/promises';
import { setTimeout as sleep } from 'node:timers/promises';

const MIGRATIONS_DIR = new URL('../migrations/', import.meta.url);
const MIGRATION_LOCK_ID = 4_242_001; // any constant; serialises migrations across replicas

export function createPool(connectionString, logger) {
  const pool = new pg.Pool({
    connectionString,
    max: 10,
    connectionTimeoutMillis: 2_000, // fail fast instead of hanging when the DB is down
    idleTimeoutMillis: 30_000,
  });
  // Without this handler, an idle client losing its connection (DB restart, Postgres pod
  // deleted) emits an unhandled 'error' event and CRASHES the process. With it, the API
  // stays alive, /readyz reports 503, and it recovers when the DB comes back.
  pool.on('error', (err) => logger?.warn({ err }, 'idle postgres client error'));
  return pool;
}

// Runs every migration file, in name order, on every start, so each one must be safe to
// repeat (IF NOT EXISTS). Good enough for a few tables. Real projects use a migration tool (e.g. node-pg-migrate)
// run as a separate step/Job before the new version starts.
export async function migrate(pool) {
  const files = (await readdir(MIGRATIONS_DIR)).filter((name) => name.endsWith('.sql')).sort();
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query('SELECT pg_advisory_xact_lock($1)', [MIGRATION_LOCK_ID]);
    for (const file of files) {
      await client.query(await readFile(new URL(file, MIGRATIONS_DIR), 'utf8'));
    }
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}

// The DB may start after us (Kubernetes gives no ordering guarantee), so retry briefly.
export async function migrateWithRetry(pool, logger, attempts = 15, delayMs = 2_000) {
  for (let i = 1; i <= attempts; i++) {
    try {
      await migrate(pool);
      logger.info('database migrated');
      return;
    } catch (err) {
      if (i === attempts) throw err;
      logger.warn({ err: err.message, attempt: i }, 'database not ready, retrying');
      await sleep(delayMs);
    }
  }
}
