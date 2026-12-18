import { Queue } from 'bullmq';
import { Redis } from 'ioredis';
import { config } from '../config.js';
import { logger } from './logger.js';

export interface PushJob {
  userIds: string[];
  title: string;
  body: string;
  /** Deep link the app opens, e.g. veyamoney://group/<id>. */
  link?: string;
  /** Collapses repeats of the same notification on the device. */
  collapseId?: string;
  /** Which switch in the app's notification settings governs this push (e.g. "Groups" → notifyGroups). */
  topic?: 'Groups' | 'Bills';
  /** The group it's about, so someone who muted that one group doesn't get it (settings `mutedGroups`). */
  groupId?: string;
  /** A bill reminder: when the bill was last changed (ms). A phone that hasn't opened since then has its own
   *  reminders for the old bill, so it gets this one from the server. */
  changedAt?: number;
  /** A silent push (no title, body or sound): it only wakes the app to fetch what changed. Title and body are
   *  then empty. Settings that turn pushes off don't apply: nothing shows. */
  silent?: boolean;
  /** Only these device tokens (a retry of the ones Apple asked to try later). */
  tokens?: string[];
  /** How many times this push has been retried after "try later" (RP9). */
  retry?: number;
}

/**
 * What a push may say in the logs: its ids and kind, never its title or body (they name people, groups and
 * amounts).
 */
export function pushLog(job: PushJob) {
  return { users: job.userIds, topic: job.topic ?? null, collapseId: job.collapseId ?? null };
}

export const QUEUES = { push: 'push', reminders: 'reminders', cleanup: 'cleanup' } as const;

export const redis = config.REDIS_URL ? new Redis(config.REDIS_URL, { maxRetriesPerRequest: null }) : null;
const pushQueue = redis ? new Queue<PushJob>(QUEUES.push, { connection: redis }) : null;

/** Queue several pushes in one round trip to Redis. */
export async function enqueuePushes(jobs: PushJob[]): Promise<void> {
  const real = jobs.filter((j) => j.userIds.length > 0);
  if (real.length === 0) return;
  if (!pushQueue) {
    logger.debug({ count: real.length }, 'pushes skipped (no Redis)');
    return;
  }
  await pushQueue.addBulk(real.map((data) => ({ name: 'send', data, opts: JOB_OPTIONS })));
}

const JOB_OPTIONS = { removeOnComplete: 1000, removeOnFail: 1000, attempts: 3, backoff: { type: 'exponential', delay: 5000 } } as const;

/** Queue a push to some users. Without Redis (tests), it's logged and skipped. */
export async function enqueuePush(job: PushJob): Promise<void> {
  if (job.userIds.length === 0) return;
  if (!pushQueue) {
    logger.debug(pushLog(job), 'push skipped (no Redis)');
    return;
  }
  await pushQueue.add('send', job, JOB_OPTIONS);
}

/**
 * Queue a push to go after `delay` ms. With `jobId`, another one with the same id while this one waits is dropped,
 * so a burst of changes sends one push.
 */
export async function enqueuePushLater(job: PushJob, delay: number, jobId?: string): Promise<void> {
  if (job.userIds.length === 0) return;
  if (!pushQueue) {
    logger.debug(pushLog(job), 'push skipped (no Redis)');
    return;
  }
  await pushQueue.add('send', job, { ...JOB_OPTIONS, delay, ...(jobId ? { jobId } : {}) });
}

/**
 * Bills or EMIs changed on this account (paid on another phone, ticked off by a bank SMS, edited): a silent push
 * wakes the account's phones to fetch them and schedule their reminders again (RP5). One per account per half
 * minute, however many changed.
 */
export async function billsChanged(userId: string): Promise<void> {
  const slot = Math.floor(Date.now() / 30_000);
  await enqueuePushLater({ userIds: [userId], title: '', body: '', silent: true, collapseId: 'bills-changed' }, 5_000, `bills-changed-${userId}-${slot}`);
}
