import { rateLimit } from 'express-rate-limit';
import { isTest } from '../config.js';

const common = { standardHeaders: 'draft-7' as const, legacyHeaders: false, skip: () => isTest };

/** Sign-in endpoints: per IP. */
export const authLimiter = rateLimit({
  ...common,
  windowMs: 15 * 60_000,
  limit: 30,
  message: { error: { code: 'rate_limited', message: 'Too many sign-in attempts, try again in a few minutes' } },
});

/** Wren: per user, it costs money. */
export const aiLimiter = rateLimit({
  ...common,
  windowMs: 60 * 60_000,
  limit: 60,
  keyGenerator: (req) => req.userId ?? req.ip ?? 'anon',
  message: { error: { code: 'rate_limited', message: 'Wren needs a break, try again in a bit' } },
});

/** Opening and accepting invites: per user, so nobody can work through codes until one fits. */
export const inviteLimiter = rateLimit({
  ...common,
  windowMs: 15 * 60_000,
  limit: 30,
  keyGenerator: (req) => req.userId ?? req.ip ?? 'anon',
  message: { error: { code: 'rate_limited', message: 'Too many invite tries, try again in a few minutes' } },
});
