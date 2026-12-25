import { describe, it, expect } from 'vitest';
import request from 'supertest';
import pino from 'pino';
import { createApp } from '../../src/app.js';

// No database here: a fake pool lets us test HTTP behaviour and the probe logic in isolation.
const logger = pino({ level: 'silent' });
const healthyPool = { query: async () => ({ rows: [{ '?column?': 1 }], rowCount: 1 }) };
const deadPool = { query: async () => { throw new Error('connect ECONNREFUSED'); } };
const hangingPool = { query: () => new Promise(() => {}) };
const mustNotBeCalledPool = { query: async () => { throw new Error('pool.query should not be called'); } };

describe('probes', () => {
  it('/healthz is 200 even when the database is down (liveness ignores dependencies)', async () => {
    const res = await request(createApp({ pool: deadPool, logger })).get('/healthz');
    expect(res.status).toBe(200);
  });

  it('/readyz is 200 when the database answers', async () => {
    const res = await request(createApp({ pool: healthyPool, logger })).get('/readyz');
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ status: 'ready' });
  });

  it('/readyz is 503 when the database is down', async () => {
    const res = await request(createApp({ pool: deadPool, logger })).get('/readyz');
    expect(res.status).toBe(503);
    expect(res.body.status).toBe('db_unavailable');
  });

  it('/readyz is 503 when the database hangs (times out instead of hanging the probe)', async () => {
    const res = await request(createApp({ pool: hangingPool, logger })).get('/readyz');
    expect(res.status).toBe(503);
  });

  it('/readyz is 503 while shutting down, even with a healthy database', async () => {
    const res = await request(createApp({ pool: healthyPool, logger, readiness: { shuttingDown: true } })).get('/readyz');
    expect(res.status).toBe(503);
    expect(res.body.status).toBe('shutting_down');
  });
});

describe('request validation (rejected before touching the database)', () => {
  const app = createApp({ pool: mustNotBeCalledPool, logger });

  it('POST /orders without Idempotency-Key is 400', async () => {
    const res = await request(app).post('/orders').send({ customerId: 'c', items: [] });
    expect(res.status).toBe(400);
    expect(res.body.error).toBe('missing_or_invalid_idempotency_key');
  });

  it('POST /orders with an invalid body is 400 with details', async () => {
    const res = await request(app).post('/orders').set('Idempotency-Key', 'k1').send({ customerId: '' });
    expect(res.status).toBe(400);
    expect(res.body.error).toBe('validation_failed');
    expect(res.body.details.length).toBeGreaterThan(0);
  });

  it('POST /orders with malformed JSON is 400, not 500', async () => {
    const res = await request(app)
      .post('/orders')
      .set('Idempotency-Key', 'k1')
      .set('Content-Type', 'application/json')
      .send('{"customerId":');
    expect(res.status).toBe(400);
  });

  it('GET /orders/:id with a non-UUID is 404 without querying the database', async () => {
    const res = await request(app).get('/orders/not-a-uuid');
    expect(res.status).toBe(404);
  });

  it('unknown routes are JSON 404s and responses carry a request id', async () => {
    const res = await request(app).get('/nope');
    expect(res.status).toBe(404);
    expect(res.body).toEqual({ error: 'not_found' });
    expect(res.headers['x-request-id']).toBeTruthy();
  });
});
