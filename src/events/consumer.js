// Handles one order.created event. Returns false if this event was already handled.
//
// "Mark as handled" and "do the work" are in ONE transaction: either both happen or neither
// does. If the work fails, the mark is rolled back too, so a redelivery can try again.
export async function handleOrderCreated(pool, { eventId, orderId }) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const marked = await client.query(
      'INSERT INTO processed_events (event_id) VALUES ($1) ON CONFLICT DO NOTHING',
      [eventId],
    );
    if (marked.rowCount === 1) {
      await client.query("INSERT INTO notifications (order_id, kind) VALUES ($1, 'order_confirmation')", [orderId]);
    }
    await client.query('COMMIT');
    return marked.rowCount === 1;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}
