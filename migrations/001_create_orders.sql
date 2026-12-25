-- 001: orders table.
-- The UNIQUE constraint on idempotency_key is what makes POST /orders safe to retry:
-- the database, not application code, guarantees one order per key, even under concurrency.
-- Simplifications (fine for this project, worth naming in an interview):
--   * keys are global; real APIs scope them per client/customer
--   * keys never expire; real APIs keep them ~24h and clean up
CREATE TABLE IF NOT EXISTS orders (
  id               uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  idempotency_key  text        NOT NULL,
  request_hash     text        NOT NULL,
  customer_id      text        NOT NULL,
  items            jsonb       NOT NULL,
  total_cents      bigint      NOT NULL CHECK (total_cents >= 0),
  status           text        NOT NULL DEFAULT 'created',
  created_at       timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT orders_idempotency_key_unique UNIQUE (idempotency_key)
);
