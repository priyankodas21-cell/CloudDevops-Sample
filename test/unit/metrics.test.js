import { describe, it, expect } from 'vitest';
import request from 'supertest';
import pino from 'pino';
import { createApp } from '../../src/app.js';
import { createMetrics, createMetricsServer } from '../../src/metrics.js';

const logger = pino({ level: 'silent' });
const okPool = { query: async () => ({ rows: [], rowCount: 0 }) };
const deadPool = { query: async () => { throw new Error('connect ECONNREFUSED'); } };
const ID = '3f1c6c1e-6a3b-4c0e-9a51-2a2f5f0f8b11';

describe('metrics', () => {
  it('labels requests by route pattern, not by URL', async () => {
    const metrics = createMetrics();
    await request(createApp({ pool: okPool, logger, metrics })).get(`/orders/${ID}`);
    const text = await metrics.registry.metrics();
    expect(text).toMatch(/duration_seconds_count\{method="GET",route="\/orders\/:id",status_code="404"\} 1/);
    expect(text).not.toContain(ID);
  });

  it('counts a database failure as a 500 (this is what burns the error budget)', async () => {
    const metrics = createMetrics();
    await request(createApp({ pool: deadPool, logger, metrics })).get(`/orders/${ID}`);
    expect(await metrics.registry.metrics()).toMatch(/duration_seconds_count\{[^}]*status_code="500"\} 1/);
  });

  it('does not count probes', async () => {
    const metrics = createMetrics();
    const app = createApp({ pool: okPool, logger, metrics });
    await request(app).get('/healthz');
    await request(app).get('/readyz');
    expect(await metrics.registry.metrics()).not.toContain('duration_seconds_count{');
  });

  it('are served on the metrics server only, not on the public app', async () => {
    const metrics = createMetrics();
    expect((await request(createMetricsServer(metrics.registry)).get('/metrics')).status).toBe(200);
    expect((await request(createApp({ pool: okPool, logger, metrics })).get('/metrics')).status).toBe(404);
  });
});
