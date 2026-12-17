import './instrument.js'; // first: Sentry (a no-op without SENTRY_DSN)
import { createServer } from 'node:http';
import { Queue, Worker } from 'bullmq';
import { config } from '../config.js';
import { jobsDone, registry, watchQueues } from '../lib/metrics.js';
import { prisma } from '../lib/db.js';
import { logger } from '../lib/logger.js';
import { QUEUES, redis, type PushJob } from '../lib/queue.js';
import { closeSentry, reportJobFailure } from '../lib/sentry.js';
import { closePush, sendPush } from './push.js';
import { runCleanup } from './cleanup.js';
import { runDailyReminders } from './reminders.js';
import { writeIssue } from '../services/magazine.js';

if (!redis) {
  logger.error('REDIS_URL is not set; the worker needs Redis');
  process.exit(1);
}
const connection = redis;

const push = new Worker<PushJob>(QUEUES.push, async (job) => sendPush(job.data), { connection, concurrency: 10 });

const reminders = new Worker(QUEUES.reminders, async () => {
  const due = await runDailyReminders();
  logger.info({ count: due.length }, 'daily reminders queued');
  return { count: due.length };
}, { connection });

const cleanup = new Worker(QUEUES.cleanup, async () => {
  const removed = await runCleanup();
  logger.info(removed, 'cleanup done');
  return removed;
}, { connection });

// The week's magazine: written in the first run of the week that gets through, then every later run finds it there.
const magazine = new Worker(QUEUES.magazine, async () => {
  const result = await writeIssue();
  logger.info({ result }, 'magazine');
  return { result };
}, { connection, lockDuration: 15 * 60_000 });

// 9 am India time, every day. Upserting keeps exactly one schedule however many times the worker restarts.
const reminderQueue = new Queue(QUEUES.reminders, { connection });
await reminderQueue.upsertJobScheduler('daily-bills', { pattern: '0 9 * * *', tz: 'Asia/Kolkata' }, { name: 'daily' });
// Housekeeping at 3:30 am India time, when hardly anyone is using the app.
const cleanupQueue = new Queue(QUEUES.cleanup, { connection });
await cleanupQueue.upsertJobScheduler('daily-cleanup', { pattern: '30 3 * * *', tz: 'Asia/Kolkata' }, { name: 'daily' });

// Hourly, so a failed write is tried again (a few times a week at most) and a new server doesn't wait for Monday.
const magazineQueue = new Queue(QUEUES.magazine, { connection });
await magazineQueue.upsertJobScheduler('weekly-magazine', { pattern: '30 * * * *', tz: 'Asia/Kolkata' }, { name: 'hourly', opts: { removeOnComplete: 50, removeOnFail: 50 } });

for (const w of [push, reminders, cleanup, magazine]) {
  w.on('failed', (job, err) => {
    jobsDone.inc({ queue: w.name, result: 'failed' });
    logger.error({ queue: w.name, job: job?.id, err }, 'job failed');
    reportJobFailure(w.name, job, err);
  });
  w.on('completed', () => jobsDone.inc({ queue: w.name, result: 'completed' }));
}

// The worker's own /metrics for Prometheus (it serves nothing else). Inside the private network only:
// don't publish this port; with METRICS_TOKEN set it needs the token too.
watchQueues([new Queue(QUEUES.push, { connection }), reminderQueue, cleanupQueue, magazineQueue]);
const metricsServer = createServer(async (req, res) => {
  const token = config.METRICS_TOKEN;
  if (req.url !== '/metrics') return void res.writeHead(404).end();
  if (token && req.headers.authorization !== `Bearer ${token}`) return void res.writeHead(401).end();
  res.writeHead(200, { 'content-type': registry.contentType }).end(await registry.metrics());
}).listen(config.METRICS_PORT, () => logger.info(`worker metrics on :${config.METRICS_PORT}/metrics`));
logger.info('worker running: push, reminders (09:00 IST), cleanup (03:30 IST), magazine (weekly)');

async function shutdown() {
  metricsServer.close();
  await Promise.allSettled([push.close(), reminders.close(), cleanup.close(), magazine.close(), reminderQueue.close(), cleanupQueue.close(), magazineQueue.close()]);
  closePush();
  await Promise.allSettled([prisma.$disconnect(), connection.quit(), closeSentry()]);
  process.exit(0);
}
process.on('SIGTERM', () => void shutdown());
process.on('SIGINT', () => void shutdown());
