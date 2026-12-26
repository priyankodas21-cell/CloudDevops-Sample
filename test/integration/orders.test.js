import { beforeAll, afterAll, describe, it, expect } from 'vitest';
import request from 'supertest';
import pino from 'pino';
import { randomUUID } from 'node:crypto';
import { loadConfig } from '../../src/config.js';
import { createPool, migrate } from '../../src/db.js';
import { createApp } from '../../src/app.js';

// Runs against REAL Postgres (from docker-compose.yml): `npm run db:up` first.
const logger = pino({ level: 'silent' });
let pool;
let app;

beforeAll(async () => {
  pool = createPool(loadConfig().databaseUrl, logger);
  try {
    await pool.query('SELECT 1');
  } catch (err) {
    throw new Error(`Integration tests need Postgres. Start it with: npm run db:up\n(${err.message})`, { cause: err });
  }
  await migrate(pool);
  app = createApp({ pool, logger });
});

afterAll(async () => {
  await pool?.end();
});

const orderBody = () => ({
  customerId: 'cust-42',
  items: [{ sku: 'COFFEE-1KG', quantity: 2, unitPriceCents: 1899 }],
});
const post = (key, body = orderBody()) => request(app).post('/orders').set('Idempotency-Key', key).send(body);

describe('POST /orders', () => {
  it('creates an order: 201, Location header, server-computed total', async () => {
    const res = await post(randomUUID());
    expect(res.status).toBe(201);
    expect(res.headers.location).toBe(`/orders/${res.body.id}`);
    expect(res.body).toMatchObject({ customerId: 'cust-42', totalCents: 3798, status: 'created' });
    expect(res.headers['idempotent-replayed']).toBeUndefined();
  });

  it('a retry with the same key and body returns the SAME order, not a duplicate', async () => {
    const key = randomUUID();
    const first = await post(key);
    const retry = await post(key);
    expect(retry.status).toBe(201);
    expect(retry.headers['idempotent-replayed']).toBe('true');
    expect(retry.body.id).toBe(first.body.id);

    const { rows } = await pool.query('SELECT count(*)::int AS n FROM orders WHERE idempotency_key = $1', [key]);
    expect(rows[0].n).toBe(1);
  });

  it('reusing a key with a DIFFERENT body is 422', async () => {
    const key = randomUUID();
    await post(key);
    const other = orderBody();
    other.items[0].quantity = 5;
    const res = await post(key, other);
    expect(res.status).toBe(422);
    expect(res.body.error).toBe('idempotency_key_reused');
  });

  it('10 concurrent requests with one key create exactly one order (the unique constraint wins)', async () => {
    const key = randomUUID();
    const responses = await Promise.all(Array.from({ length: 10 }, () => post(key)));

    expect(responses.every((r) => r.status === 201)).toBe(true);
    expect(new Set(responses.map((r) => r.body.id)).size).toBe(1);
    expect(responses.filter((r) => r.headers['idempotent-replayed'] !== 'true')).toHaveLength(1);

    const { rows } = await pool.query('SELECT count(*)::int AS n FROM orders WHERE idempotency_key = $1', [key]);
    expect(rows[0].n).toBe(1);
  });

  it('stores items as jsonb (not a Postgres array)', async () => {
    const res = await post(randomUUID());
    const { rows } = await pool.query('SELECT jsonb_typeof(items) AS t FROM orders WHERE id = $1', [res.body.id]);
    expect(rows[0].t).toBe('array');
  });
});

describe('GET /orders/:id', () => {
  it('returns a created order', async () => {
    const created = await post(randomUUID());
    const res = await request(app).get(`/orders/${created.body.id}`);
    expect(res.status).toBe(200);
    expect(res.body).toEqual(created.body);
  });

  it('is 404 for an unknown id', async () => {
    const res = await request(app).get(`/orders/${randomUUID()}`);
    expect(res.status).toBe(404);
  });
});

describe('/readyz against the real database', () => {
  it('is 200', async () => {
    const res = await request(app).get('/readyz');
    expect(res.status).toBe(200);
  });
});
