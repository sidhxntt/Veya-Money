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

if (!redis) {
  logger.error('REDIS_URL is not set; the worker needs Redis');
  process.exit(1);
}
const connection = redis;

const push = new Worker<PushJob>(QUEUES.push, async (job) => sendPush(job.data), { connection, concurrency: 10 });

/** Today's date in India, and the hour there. */
const india = (now = new Date()) => {
  const parts = Object.fromEntries(new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23' })
    .formatToParts(now).map((p) => [p.type, p.value]));
  return { date: `${parts.year}-${parts.month}-${parts.day}`, hour: Number(parts.hour) };
};
const REMINDED_KEY = 'reminders:last-day';

const reminders = new Worker(QUEUES.reminders, async () => {
  // Once a day, however it was started (the 9 am schedule, or the catch-up below after a restart).
  const today = india().date;
  if ((await connection.get(REMINDED_KEY)) === today) return { count: 0, skipped: true };
  const due = await runDailyReminders();
  await connection.set(REMINDED_KEY, today);
  logger.info({ count: due.length }, 'daily reminders queued');
  return { count: due.length };
}, { connection });

const cleanup = new Worker(QUEUES.cleanup, async () => {
  const removed = await runCleanup();
  logger.info(removed, 'cleanup done');
  return removed;
}, { connection });

// 9 am India time, every day. Upserting keeps exactly one schedule however many times the worker restarts.
const reminderQueue = new Queue(QUEUES.reminders, { connection });
await reminderQueue.upsertJobScheduler('daily-bills', { pattern: '0 9 * * *', tz: 'Asia/Kolkata' }, { name: 'daily' });
// The worker was down at 9 am (a deploy, a crash): the schedule doesn't run a missed day, so today's reminders
// are sent now. The very first run only notes the day, since it can't tell whether 9 am was missed.
{
  const { date, hour } = india();
  const last = await connection.get(REMINDED_KEY);
  if (last === null) await connection.set(REMINDED_KEY, hour >= 9 ? date : '');
  else if (hour >= 9 && last !== date) await reminderQueue.add('catch-up', {}, { jobId: `catch-up-${date}`, removeOnComplete: 10, removeOnFail: 10 });
}
// Housekeeping at 3:30 am India time, when hardly anyone is using the app.
const cleanupQueue = new Queue(QUEUES.cleanup, { connection });
await cleanupQueue.upsertJobScheduler('daily-cleanup', { pattern: '30 3 * * *', tz: 'Asia/Kolkata' }, { name: 'daily' });

// The weekly magazine was removed. Its hourly schedule and any waiting jobs are still in Redis from earlier versions:
// take them out, or the schedule would go on adding jobs nothing reads. Safe on every start; quiet when already gone.
const retiredMagazine = new Queue('magazine', { connection });
await retiredMagazine.removeJobScheduler('weekly-magazine').catch(() => {});
await retiredMagazine.obliterate({ force: true }).catch(() => {});
await retiredMagazine.close();

for (const w of [push, reminders, cleanup]) {
  w.on('failed', (job, err) => {
    jobsDone.inc({ queue: w.name, result: 'failed' });
    logger.error({ queue: w.name, job: job?.id, err }, 'job failed');
    reportJobFailure(w.name, job, err);
  });
  w.on('completed', () => jobsDone.inc({ queue: w.name, result: 'completed' }));
}

// The worker's own /metrics for Prometheus (it serves nothing else). Inside the private network only:
// don't publish this port; with METRICS_TOKEN set it needs the token too.
watchQueues([new Queue(QUEUES.push, { connection }), reminderQueue, cleanupQueue]);
const metricsServer = createServer(async (req, res) => {
  const token = config.METRICS_TOKEN;
  if (req.url !== '/metrics') return void res.writeHead(404).end();
  if (token && req.headers.authorization !== `Bearer ${token}`) return void res.writeHead(401).end();
  res.writeHead(200, { 'content-type': registry.contentType }).end(await registry.metrics());
}).listen(config.METRICS_PORT, () => logger.info(`worker metrics on :${config.METRICS_PORT}/metrics`));
logger.info('worker running: push, reminders (09:00 IST), cleanup (03:30 IST)');

async function shutdown() {
  metricsServer.close();
  await Promise.allSettled([push.close(), reminders.close(), cleanup.close(), reminderQueue.close(), cleanupQueue.close()]);
  closePush();
  await Promise.allSettled([prisma.$disconnect(), connection.quit(), closeSentry()]);
  process.exit(0);
}
process.on('SIGTERM', () => void shutdown());
process.on('SIGINT', () => void shutdown());
