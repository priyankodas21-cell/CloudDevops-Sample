const COLUMNS = 'id, request_hash, customer_id, items, total_cents, status, created_at';

function toOrder(row) {
  return {
    id: row.id,
    customerId: row.customer_id,
    items: row.items,
    totalCents: Number(row.total_cents), // bigint arrives as a string from pg
    status: row.status,
    createdAt: row.created_at.toISOString(),
  };
}

// Idempotent create. Two concurrent requests with the same key both run this INSERT;
// Postgres makes the second one wait for the first, then DO NOTHING. The follow-up
// SELECT then returns the order the first request created.
export async function createOrder(pool, { idempotencyKey, requestHash, order }) {
  const inserted = await pool.query(
    `INSERT INTO orders (idempotency_key, request_hash, customer_id, items, total_cents)
     VALUES ($1, $2, $3, $4, $5)
     ON CONFLICT (idempotency_key) DO NOTHING
     RETURNING ${COLUMNS}`,
    // JSON.stringify matters: pg would turn a JS array into a Postgres ARRAY, not jsonb.
    [idempotencyKey, requestHash, order.customerId, JSON.stringify(order.items), order.totalCents],
  );
  if (inserted.rowCount === 1) {
    return { created: true, order: toOrder(inserted.rows[0]) };
  }

  const existing = await pool.query(`SELECT ${COLUMNS} FROM orders WHERE idempotency_key = $1`, [idempotencyKey]);
  const row = existing.rows[0];
  if (!row) throw new Error('idempotency conflict but no existing row found');
  return { created: false, sameRequest: row.request_hash === requestHash, order: toOrder(row) };
}

export async function getOrder(pool, id) {
  const result = await pool.query(`SELECT ${COLUMNS} FROM orders WHERE id = $1`, [id]);
  return result.rows[0] ? toOrder(result.rows[0]) : null;
}
