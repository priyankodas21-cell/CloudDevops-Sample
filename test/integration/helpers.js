import { randomUUID } from 'node:crypto';
import { loadConfig } from '../../src/config.js';
import { createPool, migrate } from '../../src/db.js';

// Each caller gets its own Postgres schema, so a worker running in Compose (or another test
// file) can't take events out of this test's outbox.
export async function createTestSchema() {
  const schema = `test_${randomUUID().replaceAll('-', '')}`;
  const admin = createPool(loadConfig().databaseUrl);
  await admin.query(`CREATE SCHEMA ${schema}`);
  const url = new URL(loadConfig().databaseUrl);
  url.searchParams.set('options', `-c search_path=${schema}`);
  const pool = createPool(url.href);
  await migrate(pool);
  return {
    pool,
    databaseUrl: url.href,
    async drop() {
      await pool.end();
      await admin.query(`DROP SCHEMA ${schema} CASCADE`);
      await admin.end();
    },
  };
}

export const newOrder = () => ({
  idempotencyKey: randomUUID(),
  requestHash: 'hash',
  order: { customerId: 'cust-42', items: [{ sku: 'TEA', quantity: 1, unitPriceCents: 450 }], totalCents: 450 },
});
