import pg from 'pg';
import { readFile } from 'node:fs/promises';

const MIGRATION_FILE = new URL('../migrations/001_create_orders.sql', import.meta.url);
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

// Good enough for one table. Real projects use a migration tool (e.g. node-pg-migrate)
// run as a separate step/Job before the new version starts.
export async function migrate(pool) {
  const sql = await readFile(MIGRATION_FILE, 'utf8');
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query('SELECT pg_advisory_xact_lock($1)', [MIGRATION_LOCK_ID]);
    await client.query(sql);
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}
