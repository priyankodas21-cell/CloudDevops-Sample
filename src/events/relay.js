// Moves events from the outbox table to Pub/Sub. Returns how many were published.
//
// The delete is only committed after Pub/Sub has accepted every event. If publishing fails,
// the rollback puts the rows back and they are retried. If we crash between publishing and
// COMMIT, the events are published twice, which is safe because the consumer is idempotent.
export async function relayOnce(pool, publish, limit = 100) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    // SKIP LOCKED: several workers can run this at once without taking the same rows.
    const { rows } = await client.query(
      `WITH batch AS (
         SELECT id FROM outbox ORDER BY created_at LIMIT $1 FOR UPDATE SKIP LOCKED
       )
       DELETE FROM outbox USING batch WHERE outbox.id = batch.id
       RETURNING outbox.id, outbox.type, outbox.payload`,
      [limit],
    );
    await Promise.all(rows.map((event) => publish(event)));
    await client.query('COMMIT');
    return rows.length;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}
