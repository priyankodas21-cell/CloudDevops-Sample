import { setTimeout as sleep } from 'node:timers/promises';
import { PubSub, SubscriptionCloseBehaviors, Duration } from '@google-cloud/pubsub';
import { loadConfig } from './config.js';
import { createLogger } from './logger.js';
import { createPool, migrateWithRetry } from './db.js';
import { relayOnce } from './events/relay.js';
import { handleOrderCreated } from './events/consumer.js';
import { withTimeout } from './timeout.js';

// A separate process from the API, with two jobs:
//   1. relay:   outbox table -> Pub/Sub
//   2. consume: Pub/Sub -> handleOrderCreated
// The API never talks to Pub/Sub, so orders keep working when Pub/Sub is down.
const POLL_MS = 500;
const RETRY_MS = 2_000;
const PUBLISH_TIMEOUT_MS = 5_000;

const config = loadConfig();
const logger = createLogger(config.logLevel, 'quickorder-worker');
const pool = createPool(config.databaseUrl, logger);
await migrateWithRetry(pool, logger);

// With PUBSUB_EMULATOR_HOST set, the client library talks to the emulator, not Google Cloud.
const pubsub = new PubSub({ projectId: config.pubsubProjectId });
if (process.env.PUBSUB_EMULATOR_HOST) {
  // The emulator starts empty every time. In a real project, Terraform would create these.
  const [topic] = await pubsub.topic(config.pubsubTopic).get({ autoCreate: true });
  await topic.subscription(config.pubsubSubscription).get({ autoCreate: true });
}
const topic = pubsub.topic(config.pubsubTopic);
const subscription = pubsub.subscription(config.pubsubSubscription, {
  flowControl: { maxMessages: 5 }, // fewer than the DB pool's 10 connections
  closeOptions: { behavior: SubscriptionCloseBehaviors.WaitForProcessing, timeout: Duration.from({ seconds: 5 }) },
});

// --- 1. Relay
let stopping = false;
const publish = (event) =>
  withTimeout(
    topic.publishMessage({ json: event.payload, attributes: { eventId: event.id, type: event.type } }),
    PUBLISH_TIMEOUT_MS,
  );

async function relayLoop() {
  while (!stopping) {
    try {
      const count = await relayOnce(pool, publish);
      if (count > 0) logger.info({ count }, 'events published');
      else await sleep(POLL_MS);
    } catch (err) {
      logger.warn({ err }, 'publishing failed, events stay in the outbox');
      await sleep(RETRY_MS);
    }
  }
}

// --- 2. Consume. ack = "done, don't send it again". nack = "failed, send it again".
subscription.on('message', async (message) => {
  const { eventId, type } = message.attributes;
  try {
    if (type !== 'order.created') {
      logger.warn({ eventId, type }, 'unknown event type ignored');
    } else {
      const { orderId } = JSON.parse(message.data.toString());
      const handled = await handleOrderCreated(pool, { eventId, orderId });
      logger.info({ eventId, orderId }, handled ? 'event handled' : 'duplicate event ignored');
    }
    message.ack();
  } catch (err) {
    logger.error({ err, eventId }, 'event failed, will be redelivered');
    await sleep(RETRY_MS); // don't spin on an event that keeps failing
    message.nack();
  }
});
// The library already retries temporary errors. What reaches us here is permanent (such as
// a missing subscription after an emulator restart), so exit and let the platform restart us.
subscription.on('error', (err) => {
  logger.fatal({ err }, 'subscription failed');
  process.exit(1);
});

const relay = relayLoop();
logger.info('worker started');

// --- Graceful shutdown: finish what's in progress, take nothing new.
async function shutdown(signal) {
  if (stopping) return;
  stopping = true;
  logger.info({ signal }, 'shutdown started');
  setTimeout(() => {
    logger.error('shutdown timed out, forcing exit');
    process.exit(1);
  }, config.shutdownTimeoutMs).unref();
  try {
    await Promise.all([subscription.close(), relay]);
    await pubsub.close();
    await pool.end();
    logger.info('shutdown complete');
    process.exit(0);
  } catch (err) {
    logger.error({ err }, 'error during shutdown');
    process.exit(1);
  }
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
