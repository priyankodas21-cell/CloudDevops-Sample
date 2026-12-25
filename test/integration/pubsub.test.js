import { afterAll, afterEach, beforeAll, describe, it, expect } from 'vitest';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { fileURLToPath } from 'node:url';
import { PubSub } from '@google-cloud/pubsub';
import { createOrder } from '../../src/orders/repository.js';
import { createTestSchema, newOrder } from './helpers.js';

// The REAL worker process with the Pub/Sub emulator. Run it with `npm run test:pubsub`;
// plain `npm test` skips it, because the emulator image is large.
const WORKER = fileURLToPath(new URL('../../src/worker.js', import.meta.url));

describe.skipIf(!process.env.PUBSUB_EMULATOR_HOST)('worker with the Pub/Sub emulator', () => {
  const names = {
    PUBSUB_PROJECT_ID: 'quickorder-test',
    PUBSUB_TOPIC: `orders-${randomUUID()}`,
    PUBSUB_SUBSCRIPTION: `worker-${randomUUID()}`,
  };
  let db;
  let pubsub;
  let child;
  beforeAll(async () => {
    db = await createTestSchema();
    pubsub = new PubSub({ projectId: names.PUBSUB_PROJECT_ID });
  });
  afterEach(() => child?.kill('SIGKILL'));
  afterAll(async () => {
    await pubsub?.topic(names.PUBSUB_TOPIC).delete().catch(() => {});
    await pubsub?.close();
    await db?.drop();
  });

  it('handles a new order once, ignores duplicate deliveries, and exits 0 on SIGTERM', async () => {
    let logs = '';
    child = spawn(process.execPath, [WORKER], { env: { ...process.env, ...names, DATABASE_URL: db.databaseUrl, LOG_LEVEL: 'info' } });
    child.stdout.on('data', (chunk) => { logs += chunk; });
    child.stderr.on('data', (chunk) => { logs += chunk; });
    const exited = once(child, 'exit');
    const seen = (text, times = 1) =>
      expect.poll(() => logs.split(text).length - 1, { timeout: 10_000, message: `log: ${text}` }).toBe(times);

    await seen('worker started');
    const { order } = await createOrder(db.pool, newOrder());
    await seen('event handled');

    // Send the same event twice more, as Pub/Sub is allowed to do.
    const { rows } = await db.pool.query('SELECT event_id FROM processed_events');
    const copy = { json: { orderId: order.id }, attributes: { eventId: rows[0].event_id, type: 'order.created' } };
    const topic = pubsub.topic(names.PUBSUB_TOPIC);
    await Promise.all([topic.publishMessage(copy), topic.publishMessage(copy)]);
    await seen('duplicate event ignored', 2);

    const notifications = await db.pool.query('SELECT order_id FROM notifications');
    expect(notifications.rows).toEqual([{ order_id: order.id }]);

    child.kill('SIGTERM');
    expect((await exited)[0]).toBe(0);
    expect(logs).toContain('shutdown complete');
  }, 40_000);
});
