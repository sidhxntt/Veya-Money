import { Router } from 'express';
import { prisma } from '../lib/db.js';
import { redis } from '../lib/queue.js';

export const healthRouter = Router();

/** Liveness plus a check on Postgres and Redis. 503 if either is down. */
healthRouter.get('/', async (_req, res) => {
  const check = async (fn: () => Promise<unknown>) => {
    try { await fn(); return 'ok'; } catch { return 'down'; }
  };
  const db = await check(() => prisma.$queryRaw`SELECT 1`);
  const cache = redis ? await check(() => redis!.ping()) : 'off';
  res.status(db === 'ok' && cache !== 'down' ? 200 : 503).json({ status: db === 'ok' && cache !== 'down' ? 'ok' : 'degraded', db, redis: cache });
});
