import { createServer } from 'node:http';
import client from 'prom-client';

// One registry per app instance (not the global one), so tests can create several apps.
export function createMetrics({ defaultMetrics = false } = {}) {
  const registry = new client.Registry();
  if (defaultMetrics) client.collectDefaultMetrics({ register: registry });

  const duration = new client.Histogram({
    name: 'http_request_duration_seconds',
    help: 'HTTP request duration in seconds (probes excluded)',
    labelNames: ['method', 'route', 'status_code'],
    buckets: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5],
    registers: [registry],
  });

  function middleware(req, res, next) {
    const stop = duration.startTimer();
    res.on('finish', () => {
      // Label with the route PATTERN (/orders/:id), never the URL: one time series per
      // order id would blow up Prometheus.
      stop({ method: req.method, route: req.route?.path ?? 'unmatched', status_code: res.statusCode });
    });
    next();
  }

  return { registry, middleware };
}

// Served on its own port, so the public port never exposes metrics and a NetworkPolicy
// can restrict this one to Prometheus.
export function createMetricsServer(registry) {
  return createServer(async (req, res) => {
    if (req.url !== '/metrics') {
      res.writeHead(404).end();
      return;
    }
    try {
      const body = await registry.metrics();
      res.writeHead(200, { 'Content-Type': registry.contentType }).end(body);
    } catch {
      res.writeHead(500).end();
    }
  });
}
