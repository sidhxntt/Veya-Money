import { rateLimit, type Store } from 'express-rate-limit';
import { RedisStore, type RedisReply } from 'rate-limit-redis';
import { isTest } from '../config.js';
import { redis } from '../lib/queue.js';

/** Counted in Redis when there is one, so every API instance shares the same count (in memory otherwise). */
const store = (name: string): Store | undefined => redis
  ? new RedisStore({ prefix: `rl:${name}:`, sendCommand: (command: string, ...args: string[]) => redis!.call(command, ...args) as Promise<RedisReply> })
  : undefined;

const common = { standardHeaders: 'draft-7' as const, legacyHeaders: false, skip: () => isTest };

/** Sign-in endpoints: per IP. */
export const authLimiter = rateLimit({
  ...common,
  windowMs: 15 * 60_000,
  limit: 30,
  store: store('auth'),
  message: { error: { code: 'rate_limited', message: 'Too many sign-in attempts, try again in a few minutes' } },
});

/** Wren: per user, it costs money. */
export const aiLimiter = rateLimit({
  ...common,
  windowMs: 60 * 60_000,
  limit: 60,
  store: store('ai'),
  keyGenerator: (req) => req.userId ?? req.ip ?? 'anon',
  message: { error: { code: 'rate_limited', message: 'Wren needs a break, try again in a bit' } },
});

/** What Shortcuts handed the app (`/v1/captures`): per user, so one account can't skew the auto-logging alerts. */
export const captureLimiter = rateLimit({
  ...common,
  windowMs: 60 * 60_000,
  limit: 60,
  store: store('captures'),
  keyGenerator: (req) => req.userId ?? req.ip ?? 'anon',
  message: { error: { code: 'rate_limited', message: 'Too many, try again later' } },
});

/** SMS sent in because one was read wrong (`/v1/captures/report`): a few a day per user, each one a tap. */
export const smsReportLimiter = rateLimit({
  ...common,
  windowMs: 24 * 60 * 60_000,
  limit: 20,
  store: store('sms-report'),
  keyGenerator: (req) => req.userId ?? req.ip ?? 'anon',
  message: { error: { code: 'rate_limited', message: 'That’s plenty for today, thank you. Try again tomorrow' } },
});

/** App opens (`/v1/app/config`), per signed-in user: past the limit the config is still answered, the open
 *  just isn't counted. */
export const opensLimiter = rateLimit({
  ...common,
  windowMs: 60 * 60_000,
  limit: 30,
  store: store('opens'),
  skip: (_req, res) => isTest || !res.locals.opener,
  keyGenerator: (_req, res) => String(res.locals.opener),
  handler: (_req, res, next) => {
    res.locals.overOpens = true;
    next();
  },
});

/** Opening and accepting invites: per user, so nobody can work through codes until one fits. */
export const inviteLimiter = rateLimit({
  ...common,
  windowMs: 15 * 60_000,
  limit: 30,
  store: store('invite'),
  keyGenerator: (req) => req.userId ?? req.ip ?? 'anon',
  message: { error: { code: 'rate_limited', message: 'Too many invite tries, try again in a few minutes' } },
});
