-- 002: tables for the order.created event.

-- Events waiting to be published ("transactional outbox"). An order and its event are saved
-- together, so an event can't be lost if Pub/Sub is down. The worker deletes a row once
-- Pub/Sub has accepted it.
CREATE TABLE IF NOT EXISTS outbox (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(), -- the event id
  type        text        NOT NULL,
  payload     jsonb       NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- Events the worker has already handled. Pub/Sub can deliver a message more than once; the
-- PRIMARY KEY makes the second delivery a no-op. Same idea as orders.idempotency_key.
CREATE TABLE IF NOT EXISTS processed_events (
  event_id      uuid        PRIMARY KEY,
  processed_at  timestamptz NOT NULL DEFAULT now()
);

-- What the worker does with an event: record that the customer should be notified.
-- Deliberately no UNIQUE on order_id: processed_events is what prevents duplicates.
CREATE TABLE IF NOT EXISTS notifications (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id    uuid        NOT NULL,
  kind        text        NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
