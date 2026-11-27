import { Queue, Worker } from 'bullmq';
import { prisma } from '../lib/db.js';
import { logger } from '../lib/logger.js';
import { QUEUES, redis, type PushJob } from '../lib/queue.js';
import { closePush, sendPush } from './push.js';
import { runCleanup } from './cleanup.js';
import { runDailyReminders } from './reminders.js';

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

// 9 am India time, every day. Upserting keeps exactly one schedule however many times the worker restarts.
const reminderQueue = new Queue(QUEUES.reminders, { connection });
await reminderQueue.upsertJobScheduler('daily-bills', { pattern: '0 9 * * *', tz: 'Asia/Kolkata' }, { name: 'daily' });
// Housekeeping at 3:30 am India time, when hardly anyone is using the app.
const cleanupQueue = new Queue(QUEUES.cleanup, { connection });
await cleanupQueue.upsertJobScheduler('daily-cleanup', { pattern: '30 3 * * *', tz: 'Asia/Kolkata' }, { name: 'daily' });

for (const w of [push, reminders, cleanup]) {
  w.on('failed', (job, err) => logger.error({ queue: w.name, job: job?.id, err }, 'job failed'));
}
logger.info('worker running: push, reminders (09:00 IST), cleanup (03:30 IST)');

async function shutdown() {
  await Promise.allSettled([push.close(), reminders.close(), cleanup.close(), reminderQueue.close(), cleanupQueue.close()]);
  closePush();
  await Promise.allSettled([prisma.$disconnect(), connection.quit()]);
  process.exit(0);
}
process.on('SIGTERM', () => void shutdown());
process.on('SIGINT', () => void shutdown());
