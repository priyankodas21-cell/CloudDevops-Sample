# Day 2 — The app and its tests

**Done when:** `docker compose up` serves orders and `npm test` passes.

## Learn (15 min)

**Liveness vs readiness**

| | `/healthz` (liveness) | `/readyz` (readiness) |
|---|---|---|
| Question | "Is this process stuck or dead?" | "Should I send it traffic right now?" |
| Checks | Nothing external | The database (`SELECT 1`, 1 s timeout), plus "am I shutting down?" |
| On failure, Kubernetes... | **restarts** the container | **stops routing** to it, without restarting |
| Classic mistake | Checking the DB here. A DB outage then restarts every API pod: a restart storm that fixes nothing | Making it slow. Probes need a timeout |

**Why POST needs idempotency.** Networks fail *after* the server did the work: the client times out, retries, and without protection the customer is charged twice. The client sends an `Idempotency-Key` (a UUID per logical order). The server stores the key under a **UNIQUE constraint**, so the database guarantees one order per key, even when 10 identical requests arrive at once.

| Request | Response |
|---|---|
| New key | `201` + `Location`, order created |
| Same key, same body (a retry) | `201`, same order, header `Idempotent-Replayed: true` |
| Same key, different body | `422 idempotency_key_reused` (client bug) |
| No key | `400` |

## What's in the repo

```
src/config.js              env vars -> config (12-factor)
src/logger.js              pino JSON logs to stdout
src/db.js                  pg Pool + migration (advisory lock) + pool 'error' handler
src/orders/validate.js     pure validation, server-side total, request hash
src/orders/repository.js   INSERT ... ON CONFLICT (idempotency_key) DO NOTHING
src/app.js                 Express routes + probes (dependencies injected, so it's testable)
src/server.js              startup (migrate with retry) + SIGTERM graceful shutdown
migrations/001_create_orders.sql
test/unit/                 no DB: validation + probes with a fake pool
test/integration/          real Postgres: idempotency, concurrency, jsonb, 404s
docker-compose.yml         db (healthcheck) + api (depends_on: service_healthy)
Dockerfile                 Day 2 simple image; Day 3 hardens it
```

`/metrics` arrives on Day 11 with `prom-client`.

## Run it (type these yourself)

```bash
cd ~/code/quickorder
npm run db:up            # Postgres only, waits until healthy
npm test                 # 46 tests: unit + integration (1 more needs Pub/Sub and is skipped)
docker compose up -d --build --wait     # the whole stack
```

Create an order, then retry it:
```bash
curl -i -X POST localhost:3000/orders \
  -H 'Content-Type: application/json' \
  -H 'Idempotency-Key: my-first-order' \
  -d '{"customerId":"cust-1","items":[{"sku":"TEA","quantity":3,"unitPriceCents":450}]}'
```
Run the same command again: you get the same `id` and `Idempotent-Replayed: true`. Then change `quantity` and you get `422`.

## Experiments

1. **DB down: readiness fails, liveness doesn't, and the process survives.**
   ```bash
   docker compose stop db
   curl -s -o /dev/null -w '%{http_code}\n' localhost:3000/healthz   # 200
   curl -s -o /dev/null -w '%{http_code}\n' localhost:3000/readyz    # 503
   docker compose ps api                                              # still running
   docker compose start db; sleep 3; curl -s localhost:3000/readyz    # recovers
   ```
   Then comment out `pool.on('error', ...)` in `src/db.js`, rebuild, and repeat. The API now crashes when the DB goes away. Restore the line afterwards.
2. **Graceful shutdown.**
   ```bash
   docker compose stop api
   docker compose logs api --no-log-prefix | tail -3 | jq -c '{msg,signal}'
   docker inspect quickorder-api-1 --format '{{.State.ExitCode}}'      # 0
   ```
   You should see `shutdown started`, then about 5 s later `shutdown complete`, exit code 0. During those 5 s (`SHUTDOWN_DELAY_MS`) the API still serves requests while `/readyz` returns 503, so traffic can move away first. Run `docker compose up -d api` and then `docker compose top api`: `node` is the container's main process. If a shell wraps node and doesn't forward SIGTERM, Docker waits the full 15 s grace period and then SIGKILLs the container (exit code 137). The exec-form `CMD [...]` in the Dockerfile means you never depend on the shell's behaviour.
3. **Logs are JSON.** Run `docker compose logs api --no-log-prefix | jq 'select(.req) | {reqId: .req.id, method: .req.method, url: .req.url, status: .res.statusCode, ms: .responseTime}'`.
4. **Break a test on purpose.** Remove `JSON.stringify` around `order.items` in `src/orders/repository.js` and run `npm test` to see which test catches it.

Clean up: `docker compose down` (keeps the data volume), or `docker compose down -v` (deletes it).

## Write it down (30 min)
- `NOTES.md`: the Day 2 section.
- `REVIEW_LOG.md`: anything in the generated code you'd challenge.
- Commit: `git add -A && git commit -m "Day 2: orders API with idempotency, probes, graceful shutdown, tests"`
