// All configuration comes from environment variables (12-factor), so the same image
// runs in Compose, kind and Cloud Run with different settings.
export function loadConfig(env = process.env) {
  return {
    port: Number(env.PORT ?? 3000),
    metricsPort: Number(env.METRICS_PORT ?? 9464),
    databaseUrl: env.DATABASE_URL ?? 'postgres://quickorder:devonly@localhost:5432/quickorder',
    logLevel: env.LOG_LEVEL ?? 'info',
    // How long to keep serving after SIGTERM while /readyz returns 503. Must be shorter than
    // shutdownTimeoutMs, which limits the whole shutdown including this delay.
    shutdownDelayMs: Number(env.SHUTDOWN_DELAY_MS ?? 5_000),
    shutdownTimeoutMs: Number(env.SHUTDOWN_TIMEOUT_MS ?? 10_000),
    // Used by the worker only.
    pubsubProjectId: env.PUBSUB_PROJECT_ID ?? 'quickorder-local',
    pubsubTopic: env.PUBSUB_TOPIC ?? 'orders',
    pubsubSubscription: env.PUBSUB_SUBSCRIPTION ?? 'orders-worker',
  };
}
