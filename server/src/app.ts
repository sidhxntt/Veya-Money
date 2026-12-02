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
import { aiRouter } from './routes/ai.js';
import { authRouter } from './routes/auth.js';
import { devicesRouter } from './routes/devices.js';
import { groupsRouter, invitesRouter } from './routes/groups.js';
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

  app.use(helmet());
  app.use(cors({ origin: config.CORS_ORIGIN === '*' ? true : config.CORS_ORIGIN.split(',') }));
  app.use(compression({
    filter: (req, res) => !String(res.getHeader('content-type') ?? '').includes('text/event-stream') && compression.filter(req, res),
  }));
  app.use(express.json({ limit: '1mb' }));
  if (!isTest) app.use(pinoHttp({ logger, autoLogging: { ignore: (req) => req.url === '/health' } }));

  app.use('/health', healthRouter);
  app.use(linksRouter);
  app.use('/v1/auth', authRouter);

  const authed = [requireAuth, idempotency];
  app.use('/v1/me', authed, meRouter);
  app.use('/v1/sync', authed, syncRouter);
  app.use('/v1/groups', authed, groupsRouter);
  app.use('/v1/invites', authed, invitesRouter);
  app.use('/v1/devices', authed, devicesRouter);
  app.use('/v1/uploads', authed, uploadsRouter);
  app.use('/v1/ai', authed, aiRouter);
  app.use('/v1/upi', authed, upiRouter);

  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}
