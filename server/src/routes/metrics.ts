import { timingSafeEqual } from 'node:crypto';
import { Queue } from 'bullmq';
import { Router } from 'express';
import { config, isProd } from '../config.js';
import { QUEUES, redis } from '../lib/queue.js';
import { registry, watchQueues } from '../lib/metrics.js';

/**
 * Prometheus scrapes this. With METRICS_TOKEN set it needs `Authorization: Bearer <token>`; without one it's
 * open in development and doesn't exist in production.
 */
export const metricsRouter = Router();

if (redis) watchQueues(Object.values(QUEUES).map((name) => new Queue(name, { connection: redis! })));

metricsRouter.get('/', async (req, res) => {
  if (config.METRICS_TOKEN) {
    const given = Buffer.from(req.header('authorization')?.replace(/^Bearer /, '') ?? '');
    const expected = Buffer.from(config.METRICS_TOKEN);
    if (given.length !== expected.length || !timingSafeEqual(given, expected)) return res.status(401).end();
  } else if (isProd) {
    return res.status(404).end();
  }
  res.set('content-type', registry.contentType).send(await registry.metrics());
});
