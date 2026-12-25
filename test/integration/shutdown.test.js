import { afterAll, afterEach, beforeAll, describe, it, expect } from 'vitest';
import request from 'supertest';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { createServer } from 'node:net';
import { fileURLToPath } from 'node:url';
import { loadConfig } from '../../src/config.js';
import { createPool, migrate } from '../../src/db.js';

// Runs the REAL server process and sends it a real SIGTERM. Needs Postgres: `npm run db:up`.
const SERVER = fileURLToPath(new URL('../../src/server.js', import.meta.url));
let pool;
let child;

beforeAll(async () => {
  pool = createPool(loadConfig().databaseUrl);
  await migrate(pool);
});
afterEach(() => child?.kill('SIGKILL')); // no-op if it already exited
afterAll(() => pool?.end());

async function freePort() {
  const probe = createServer().listen(0);
  await once(probe, 'listening');
  const { port } = probe.address();
  probe.close();
  await once(probe, 'close');
  return port;
}

async function waitFor(check, what, timeoutMs = 8_000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await check()) return;
    await new Promise((resolve) => setTimeout(resolve, 25));
  }
  throw new Error(`timed out waiting for: ${what}`);
}

describe('SIGTERM', () => {
  it('reports 503 on /readyz, then refuses connections, finishes in-flight requests and exits 0', async () => {
    const port = await freePort();
    const url = `http://127.0.0.1:${port}`;
    let logs = '';
    child = spawn(process.execPath, [SERVER], {
      env: { ...process.env, PORT: port, METRICS_PORT: 0, LOG_LEVEL: 'info', SHUTDOWN_DELAY_MS: 1_000 },
    });
    child.stdout.on('data', (chunk) => { logs += chunk; });
    child.stderr.on('data', (chunk) => { logs += chunk; });
    const exited = once(child, 'exit');
    await waitFor(() => logs.includes('quickorder listening'), 'server start');

    // Hold a request in flight: an uncommitted row with the same key makes the INSERT wait.
    const key = randomUUID();
    const blocker = await pool.connect();
    try {
      const { rows } = await blocker.query('SELECT pg_backend_pid() AS pid');
      await blocker.query('BEGIN');
      await blocker.query(
        `INSERT INTO orders (idempotency_key, request_hash, customer_id, items, total_cents)
         VALUES ($1, 'x', 'x', '[]', 0)`,
        [key],
      );
      const inFlight = request(url)
        .post('/orders')
        .set('Idempotency-Key', key)
        .send({ customerId: 'cust-42', items: [{ sku: 'TEA', quantity: 1, unitPriceCents: 450 }] })
        .then((res) => res, (err) => err);
      await waitFor(async () => {
        const blocked = await pool.query('SELECT 1 FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid))', [rows[0].pid]);
        return blocked.rowCount > 0;
      }, 'request to be in flight');

      child.kill('SIGTERM');
      await waitFor(() => logs.includes('shutdown started'), 'shutdown to start');

      const ready = await request(url).get('/readyz');
      expect(ready.status).toBe(503);
      expect(ready.body.status).toBe('shutting_down');

      await waitFor(
        () => request(url).get('/healthz').then(() => false, (err) => err.message.includes('ECONNREFUSED')),
        'new connections to be refused',
      );

      await blocker.query('ROLLBACK');
      expect((await inFlight).status).toBe(201);
    } finally {
      await blocker.query('ROLLBACK');
      blocker.release();
    }

    const [exitCode] = await exited;
    expect(exitCode).toBe(0);
    expect(logs).toContain('shutdown complete');
  }, 20_000);
});
