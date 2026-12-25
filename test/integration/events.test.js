import { afterAll, beforeAll, beforeEach, describe, it, expect } from 'vitest';
import { randomUUID } from 'node:crypto';
import { createOrder } from '../../src/orders/repository.js';
import { relayOnce } from '../../src/events/relay.js';
import { handleOrderCreated } from '../../src/events/consumer.js';
import { createTestSchema, newOrder } from './helpers.js';

// Real Postgres, no Pub/Sub. The full path through Pub/Sub is in pubsub.test.js.
let db;
let pool;
beforeAll(async () => {
  db = await createTestSchema();
  pool = db.pool;
});
beforeEach(() => pool.query('TRUNCATE orders, outbox, processed_events, notifications'));
afterAll(() => db?.drop());

const count = async (table) => (await pool.query(`SELECT count(*)::int AS n FROM ${table}`)).rows[0].n;

describe('outbox', () => {
  it('saves one order.created event per order, and none for a retry', async () => {
    const input = newOrder();
    const { order } = await createOrder(pool, input);
    await createOrder(pool, input);
    const { rows } = await pool.query('SELECT type, payload FROM outbox');
    expect(rows).toEqual([{ type: 'order.created', payload: { orderId: order.id, customerId: 'cust-42', totalCents: 450 } }]);
  });

  it('publishes each event once, then removes it', async () => {
    await createOrder(pool, newOrder());
    const published = [];
    const publish = async (event) => published.push(event);
    expect(await relayOnce(pool, publish)).toBe(1);
    expect(await relayOnce(pool, publish)).toBe(0);
    expect(published).toHaveLength(1);
  });

  it('keeps the event when publishing fails', async () => {
    await createOrder(pool, newOrder());
    await expect(relayOnce(pool, async () => { throw new Error('Pub/Sub is down'); })).rejects.toThrow('Pub/Sub is down');
    expect(await count('outbox')).toBe(1);
  });
});

describe('handleOrderCreated', () => {
  it('handles an event once, even when 10 copies arrive together', async () => {
    const event = { eventId: randomUUID(), orderId: randomUUID() };
    const results = await Promise.all(Array.from({ length: 10 }, () => handleOrderCreated(pool, event)));
    expect(results.filter(Boolean)).toHaveLength(1);
    expect(await count('notifications')).toBe(1);
  });

  it('can be retried after a failure (the "handled" mark is rolled back too)', async () => {
    const eventId = randomUUID();
    await expect(handleOrderCreated(pool, { eventId, orderId: 'not-a-uuid' })).rejects.toThrow();
    expect(await handleOrderCreated(pool, { eventId, orderId: randomUUID() })).toBe(true);
    expect(await count('notifications')).toBe(1);
  });
});
