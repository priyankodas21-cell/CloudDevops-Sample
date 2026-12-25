import { setTimeout as sleep } from 'node:timers/promises';
import { loadConfig } from './config.js';
import { createLogger } from './logger.js';
import { createPool, migrate } from './db.js';
import { createApp } from './app.js';
import { createMetrics, createMetricsServer } from './metrics.js';

const config = loadConfig();
const logger = createLogger(config.logLevel);
const pool = createPool(config.databaseUrl, logger);
const readiness = { shuttingDown: false };

// The DB may start after us (Kubernetes gives no ordering guarantee), so retry briefly.
async function migrateWithRetry(attempts = 15, delayMs = 2_000) {
  for (let i = 1; i <= attempts; i++) {
    try {
      await migrate(pool);
      logger.info('database migrated');
      return;
    } catch (err) {
      if (i === attempts) throw err;
      logger.warn({ err: err.message, attempt: i }, 'database not ready, retrying');
      await sleep(delayMs);
    }
  }
}

await migrateWithRetry();

const metrics = createMetrics({ defaultMetrics: true });
createMetricsServer(metrics.registry).listen(config.metricsPort);

const app = createApp({ pool, logger, readiness, metrics });
const server = app.listen(config.port, () => {
  logger.info({ port: config.port }, 'quickorder listening');
});

// Graceful shutdown. Kubernetes, Docker and Cloud Run all send SIGTERM, wait a grace
// period, then SIGKILL. In that window we:
//   1. fail /readyz so no new traffic is routed here,
//   2. keep serving briefly, so probes see the 503 and routing has time to catch up,
//   3. stop accepting connections and let in-flight requests finish,
//   4. close the DB pool, then exit.
async function shutdown(signal) {
  if (readiness.shuttingDown) return;
  readiness.shuttingDown = true;
  logger.info({ signal }, 'shutdown started, finishing in-flight requests');

  const forceExit = setTimeout(() => {
    logger.error({ timeoutMs: config.shutdownTimeoutMs }, 'shutdown timed out, forcing exit');
    process.exit(1);
  }, config.shutdownTimeoutMs);
  forceExit.unref();

  // Ctrl+C in a terminal has no load balancer to wait for, so only SIGTERM gets the delay.
  if (signal === 'SIGTERM') await sleep(config.shutdownDelayMs);

  server.close(async (err) => {
    if (err) logger.error({ err }, 'error while closing HTTP server');
    try {
      await pool.end();
      logger.info('shutdown complete');
      process.exit(err ? 1 : 0);
    } catch (poolErr) {
      logger.error({ err: poolErr }, 'error while closing DB pool');
      process.exit(1);
    }
  });
  server.closeIdleConnections(); // idle keep-alive sockets would otherwise hold close() open
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
