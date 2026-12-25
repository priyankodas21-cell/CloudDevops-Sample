# ADR 0002: Store orders in PostgreSQL, self-hosted in the cluster

- **Status:** Accepted for local use. Hosting must change before any real use.
- **Date:** 2026-12-25

## Context

`POST /orders` must be safe to retry: the same `Idempotency-Key` must never create two orders, even when several replicas receive the same request at once. An order and its key have to be saved together or not at all.

## Decision

Use PostgreSQL 17. A `UNIQUE` constraint on `idempotency_key`, with `INSERT ... ON CONFLICT DO NOTHING`, makes the database guarantee one order per key.

Locally, Postgres runs as a one-replica StatefulSet with a 1 GiB persistent volume. Compose uses the same major version for development and tests.

## Alternatives considered

| Option | Why not |
|---|---|
| Check for the key in application code, then insert | Two concurrent requests can both find nothing and both insert |
| Redis for idempotency keys, plus a database for orders | Two systems to keep consistent; a crash between the two writes breaks the guarantee |
| Firestore or another document database | Can enforce this too, but local tests would need an emulator instead of the real database |
| SQLite | A single file does not suit several API replicas |

## Consequences

- The guarantee holds for any number of API replicas, and integration tests run against the real database engine.
- Postgres is a single point of failure. When it is down, `/readyz` fails on every replica and the API receives no traffic.
- There are no backups and no failover. `scripts/down.sh --delete` deletes the orders.
- Idempotency keys are global and never expire, so the table only grows. A real service would scope keys per customer and clean them up.

## Revisit when

The data matters, or a cloud account exists. Managed PostgreSQL, such as Cloud SQL, would add backups and failover, and the application code should need little or no change.
