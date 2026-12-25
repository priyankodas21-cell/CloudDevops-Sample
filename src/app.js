import express from 'express';
import pinoHttp from 'pino-http';
import { randomUUID } from 'node:crypto';
import { isValidIdempotencyKey, validateOrder, requestHash } from './orders/validate.js';
import { createOrder, getOrder } from './orders/repository.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const READINESS_DB_TIMEOUT_MS = 1_000;

function withTimeout(promise, ms) {
  let timer;
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error(`timed out after ${ms} ms`)), ms);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

// The app is built from injected dependencies (pool, logger, readiness state), so tests
// can pass a fake pool or a real one without starting a server.
export function createApp({ pool, logger, readiness = { shuttingDown: false }, metrics }) {
  const app = express();
  app.disable('x-powered-by');

  // --- Probes: registered before the request logger so probe traffic doesn't flood logs.

  // Liveness: "is this process able to serve at all?" Checks NOTHING external.
  // If it checked the DB, a DB outage would make Kubernetes restart every API pod,
  // which fixes nothing and adds a restart storm on top of the outage.
  app.get('/healthz', (req, res) => {
    res.json({ status: 'ok' });
  });

  // Readiness: "should I receive traffic right now?" Fails while the DB is unreachable
  // or while shutting down, so the load balancer stops sending requests here.
  app.get('/readyz', async (req, res) => {
    if (readiness.shuttingDown) {
      return res.status(503).json({ status: 'shutting_down' });
    }
    try {
      await withTimeout(pool.query('SELECT 1'), READINESS_DB_TIMEOUT_MS);
      return res.json({ status: 'ready' });
    } catch (err) {
      logger.warn({ err }, 'readiness check failed');
      return res.status(503).json({ status: 'db_unavailable' });
    }
  });

  // --- Everything below is measured (probes above would dilute the SLO) and logged as one
  // JSON line per request, with a request id.
  if (metrics) app.use(metrics.middleware);
  app.use(
    pinoHttp({
      logger,
      genReqId(req, res) {
        const id = req.headers['x-request-id'] ?? randomUUID();
        res.setHeader('x-request-id', id);
        return id;
      },
    }),
  );
  app.use(express.json({ limit: '100kb' }));

  app.post('/orders', async (req, res) => {
    const idempotencyKey = req.get('Idempotency-Key');
    if (!isValidIdempotencyKey(idempotencyKey)) {
      return res.status(400).json({
        error: 'missing_or_invalid_idempotency_key',
        message: 'Send an Idempotency-Key header (1-255 visible ASCII characters), for example a UUID.',
      });
    }

    const result = validateOrder(req.body);
    if (!result.ok) {
      return res.status(400).json({ error: 'validation_failed', details: result.errors });
    }

    const outcome = await createOrder(pool, {
      idempotencyKey,
      requestHash: requestHash(result.order),
      order: result.order,
    });

    if (!outcome.created && !outcome.sameRequest) {
      return res.status(422).json({
        error: 'idempotency_key_reused',
        message: 'This Idempotency-Key was already used with a different request body.',
      });
    }
    if (outcome.created) {
      req.log.info({ orderId: outcome.order.id }, 'order created');
    } else {
      // A retry: return the SAME response as the first time, and say so in a header.
      res.set('Idempotent-Replayed', 'true');
      req.log.info({ orderId: outcome.order.id }, 'idempotent replay');
    }
    return res.status(201).location(`/orders/${outcome.order.id}`).json(outcome.order);
  });

  app.get('/orders/:id', async (req, res) => {
    // Reject non-UUIDs here; otherwise Postgres throws "invalid input syntax" and we'd 500.
    if (!UUID_RE.test(req.params.id)) {
      return res.status(404).json({ error: 'not_found' });
    }
    const order = await getOrder(pool, req.params.id);
    if (!order) return res.status(404).json({ error: 'not_found' });
    return res.json(order);
  });

  app.use((req, res) => {
    res.status(404).json({ error: 'not_found' });
  });

  // Express 5 forwards rejected promises from async handlers to this error handler.
  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, next) => {
    if (err.status && err.status < 500) {
      // Body-parser errors: malformed JSON (400), body too large (413), etc.
      return res.status(err.status).json({ error: err.type ?? 'bad_request' });
    }
    (req.log ?? logger).error({ err }, 'unhandled error');
    return res.status(500).json({ error: 'internal_error' });
  });

  return app;
}
