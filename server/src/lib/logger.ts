import { pino, type TransportTargetOptions } from 'pino';
import { config, isProd, isTest } from '../config.js';

/**
 * Where logs go: readable lines in development; one JSON object per line otherwise. With LOKI_URL, LOKI_USER
 * and LOKI_TOKEN set they also go to Grafana Cloud Loki, labelled by service (Railway's service name, or
 * "api") so the dashboard can tell the API from the worker. Redaction happens before either.
 */
function transport() {
  if (isTest) return undefined;
  if (!isProd && config.LOG_PRETTY) {
    return { target: 'pino-pretty', options: { colorize: true, translateTime: 'HH:MM:ss' } };
  }
  if (!config.LOKI_URL || !config.LOKI_USER || !config.LOKI_TOKEN) return undefined;
  const targets: TransportTargetOptions[] = [
    { target: 'pino/file', options: { destination: 1 }, level: config.LOG_LEVEL },
    {
      target: 'pino-loki',
      level: config.LOG_LEVEL,
      options: {
        host: config.LOKI_URL,
        basicAuth: { username: config.LOKI_USER, password: config.LOKI_TOKEN },
        labels: { service: process.env.RAILWAY_SERVICE_NAME || 'api', env: config.NODE_ENV },
        // A failed push must never take the API down; the line is still on stdout.
        silenceErrors: true,
      },
    },
  ];
  return { targets };
}

export const logger = pino({
  level: isTest ? 'silent' : config.LOG_LEVEL,
  redact: [
    'req.headers.authorization', 'req.headers.cookie', '*.refreshToken', '*.accessToken', '*.code', '*.identityToken',
    '*.idToken', '*.authorizationCode', '*.nonce', '*.deviceToken', '*.token',
  ],
  transport: transport(),
});
