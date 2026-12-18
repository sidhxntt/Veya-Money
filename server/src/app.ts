import { randomUUID } from 'node:crypto';
import compression from 'compression';
import cors from 'cors';
import express from 'express';
import helmet from 'helmet';
import { pinoHttp } from 'pino-http';
import { config, isTest } from './config.js';
import { logger } from './lib/logger.js';
import { requireAuth } from './middleware/auth.js';
import { errorHandler, notFoundHandler } from './middleware/errors.js';
import { idempotency } from './middleware/idempotency.js';
import { adminRouter } from './routes/admin.js';
import { aiRouter } from './routes/ai.js';
import { appConfigRouter } from './routes/appConfig.js';
import { metricsRouter } from './routes/metrics.js';
import { httpMetrics } from './lib/metrics.js';
import { authRouter } from './routes/auth.js';
import { capturesRouter } from './routes/captures.js';
import { devicesRouter } from './routes/devices.js';
import { groupsRouter, invitesRouter, peopleRouter } from './routes/groups.js';
import { healthRouter } from './routes/health.js';
import { meRouter } from './routes/me.js';
import { syncRouter } from './routes/sync.js';
import { linksRouter } from './routes/links.js';
import { upiRouter } from './routes/upi.js';
import { uploadsRouter } from './routes/uploads.js';

export function createApp() {
  const app = express();
  app.set('trust proxy', 1);
  // Money is BigInt in the database; JSON gets plain numbers (paise fit easily in a double).
  app.set('json replacer', (_k: string, v: unknown) => (typeof v === 'bigint' ? Number(v) : v));

  // Every reply carries an X-Request-Id (the caller's, or a new one); errors quote it, so a report can be
  // matched to its log line.
  app.use((req, res, next) => {
    const given = req.header('X-Request-Id');
    req.id = given && /^[\w-]{8,64}$/.test(given) ? given : randomUUID();
    res.setHeader('X-Request-Id', String(req.id));
    next();
  });
  app.use('/metrics', metricsRouter);
  app.use(httpMetrics);
  app.use(helmet());
  // Only browsers need CORS, and only the origins listed (the app is native).
  const origins = config.CORS_ORIGIN.split(',').map((o) => o.trim()).filter(Boolean);
  if (origins.length) app.use(cors({ origin: origins.includes('*') ? true : origins }));
  app.use(compression({
    filter: (req, res) => !String(res.getHeader('content-type') ?? '').includes('text/event-stream') && compression.filter(req, res),
  }));
  // A sync push carries up to 500 records, so it gets more room than everything else.
  app.use('/v1/sync/push', express.json({ limit: '8mb' }));
  // So is a new group brought in with its history (a Splitwise export, SW1).
  const importBody = express.json({ limit: '8mb' });
  app.use((req, res, next) => (req.method === 'POST' && req.path === '/v1/groups' ? importBody(req, res, next) : next()));
  app.use(express.json({ limit: '1mb' }));
  if (!isTest) {
    app.use(pinoHttp({
      logger,
      genReqId: (req) => req.id,
      autoLogging: { ignore: (req) => req.url === '/health' },
      // One short line per request: who, what, how it went. No headers.
      serializers: {
        req: (req: { id: unknown; method: string; url: string }) => ({ id: req.id, method: req.method, url: req.url }),
        res: (res: { statusCode: number }) => ({ statusCode: res.statusCode }),
      },
    }));
  }

  app.use('/health', healthRouter);
  app.use(linksRouter);
  app.use('/v1/auth', authRouter);
  app.use('/v1/app', appConfigRouter);
  app.use('/admin', adminRouter);

  const authed = [requireAuth, idempotency];
  app.use('/v1/me', authed, meRouter);
  app.use('/v1/sync', authed, syncRouter);
  app.use('/v1/groups', authed, groupsRouter);
  app.use('/v1/invites', authed, invitesRouter);
  app.use('/v1/people', authed, peopleRouter);
  app.use('/v1/devices', authed, devicesRouter);
  app.use('/v1/uploads', authed, uploadsRouter);
  app.use('/v1/ai', authed, aiRouter);
  app.use('/v1/upi', authed, upiRouter);
  app.use('/v1/captures', authed, capturesRouter);

  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}
