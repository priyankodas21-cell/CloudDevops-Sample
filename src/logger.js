import pino from 'pino';

// One JSON object per line on stdout. The platform (Docker, Kubernetes, Cloud Logging)
// collects stdout; the app never writes log files.
export function createLogger(level = 'info', service = 'quickorder') {
  return pino({
    level,
    base: { service },
    timestamp: pino.stdTimeFunctions.isoTime,
    redact: ['req.headers.authorization', 'req.headers.cookie'],
  });
}
