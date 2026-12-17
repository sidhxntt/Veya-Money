import { timingSafeEqual } from 'node:crypto';
import { Queue } from 'bullmq';
import { Router, type NextFunction, type Request, type Response } from 'express';
import { z } from 'zod';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { notFound, unauthorized, unavailable } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { QUEUES, redis } from '../lib/queue.js';
import { query } from '../lib/validate.js';
import { authLimiter } from '../middleware/rateLimit.js';
import { publicUser } from './me.js';

/**
 * For whoever runs Veya Money, not the app: background jobs that failed, and one account at a glance (to
 * help someone whose sync or group is stuck). Needs `Authorization: Bearer <ADMIN_TOKEN>`; without
 * ADMIN_TOKEN set, /admin doesn't exist. Every call is logged ("admin").
 */
export const adminRouter = Router();

function adminOnly(req: Request, _res: Response, next: NextFunction) {
  if (!config.ADMIN_TOKEN) return next(notFound('No such endpoint'));
  const given = Buffer.from(req.header('authorization')?.replace(/^Bearer /, '') ?? '');
  const expected = Buffer.from(config.ADMIN_TOKEN);
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) return next(unauthorized());
  logger.info({ admin: true, method: req.method, url: req.originalUrl, ip: req.ip }, 'admin');
  next();
}

adminRouter.use(authLimiter, adminOnly);

const queues = new Map<string, Queue>();
function queue(name: string): Queue {
  if (!redis) throw unavailable('Background jobs need Redis');
  if (!(Object.values(QUEUES) as string[]).includes(name)) throw notFound('No such queue');
  let q = queues.get(name);
  if (!q) {
    q = new Queue(name, { connection: redis });
    queues.set(name, q);
  }
  return q;
}

/** Jobs in one state (failed by default), newest first: what ran, why it failed, how many tries. */
adminRouter.get('/jobs', async (req, res) => {
  const { queue: name, state, limit } = query(req, z.object({
    queue: z.string().default(QUEUES.push),
    state: z.enum(['failed', 'delayed', 'waiting', 'active', 'completed']).default('failed'),
    limit: z.coerce.number().int().min(1).max(200).default(50),
  }));
  const jobs = await queue(name).getJobs([state], 0, limit - 1);
  res.json({
    jobs: jobs.map((j) => ({
      id: j.id, name: j.name, data: j.data, attempts: j.attemptsMade, failedReason: j.failedReason ?? null,
      createdAt: new Date(j.timestamp), finishedAt: j.finishedOn ? new Date(j.finishedOn) : null,
    })),
  });
});

/** Run a failed job again. */
adminRouter.post('/jobs/:queue/:id/retry', async (req, res) => {
  const job = await queue(req.params.queue!).getJob(req.params.id!);
  if (!job) throw notFound('No such job');
  await job.retry();
  res.json({ retried: true });
});

/** SMS people sent in because one was read wrong, newest first, optionally for one bank: to fix the reader
 *  (and PARSER_WORDS). Digits are already X; none is linked to an account. */
adminRouter.get('/sms-reports', async (req, res) => {
  const { bank, limit } = query(req, z.object({
    bank: z.string().max(32).optional(),
    limit: z.coerce.number().int().min(1).max(200).default(50),
  }));
  const reports = await prisma.smsReport.findMany({ where: bank ? { bank } : {}, orderBy: { createdAt: 'desc' }, take: limit });
  res.json({ reports });
});

/** One account at a glance: sign-ins, sessions, devices, what it has synced, and its groups with balances. */
adminRouter.get('/users/:id', async (req, res) => {
  const id = z.string().uuid().safeParse(req.params.id);
  if (!id.success) throw notFound('No such account');
  const user = await prisma.user.findUnique({ where: { id: id.data } });
  if (!user) throw notFound('No such account');
  const [sessions, devices, records, memberships] = await Promise.all([
    prisma.session.count({ where: { userId: user.id, revokedAt: null, expiresAt: { gt: new Date() } } }),
    prisma.device.findMany({ where: { userId: user.id }, select: { environment: true, createdAt: true } }),
    prisma.record.groupBy({ by: ['entity'], where: { userId: user.id, deleted: false }, _count: true }),
    prisma.groupMember.findMany({ where: { userId: user.id }, include: { group: { select: { name: true, deleted: true } } } }),
  ]);
  res.json({
    user: publicUser(user),
    sessions,
    devices,
    records: Object.fromEntries(records.map((r) => [r.entity, r._count])),
    groups: memberships.map((m) => ({
      groupId: m.groupId, name: m.group.name, deleted: m.group.deleted, memberId: m.id, role: m.role,
      net: Number(m.net), left: m.leftAt !== null,
    })),
  });
});
