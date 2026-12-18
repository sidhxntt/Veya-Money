import { createHash } from 'node:crypto';
import type { Request } from 'express';
import { ipKeyGenerator, rateLimit, type Store } from 'express-rate-limit';
import { RedisStore, type RedisReply } from 'rate-limit-redis';
import { isTest } from '../config.js';
import { redis } from '../lib/queue.js';

/** Counted in Redis when there is one, so every API instance shares the same count (in memory otherwise). */
const store = (name: string): Store | undefined => redis
  ? new RedisStore({ prefix: `rl:${name}:`, sendCommand: (command: string, ...args: string[]) => redis!.call(command, ...args) as Promise<RedisReply> })
  : undefined;

/** The caller's address as a key; an IPv6 one by its /56 block, so a phone can't dodge a limit by changing its address
 *  within its own block (as the default key does). */
const byAddress = (req: Request) => (req.ip ? ipKeyGenerator(req.ip) : 'anon');

const common = { standardHeaders: 'draft-7' as const, legacyHeaders: false, skip: () => isTest };

/** Sign-in endpoints: per IP. */
export const authLimiter = rateLimit({
  ...common,
  windowMs: 15 * 60_000,
  limit: 30,
  store: store('auth'),
  message: { error: { code: 'rate_limited', message: 'Too many sign-in attempts, try again in a few minutes' } },
});

/**
 * Renewing a session: counted per refresh token, never per address. Every open app renews about once per access
 * token's life, so a hostel's or an office's Wi-Fi would share one address's count and lock itself out. A token
 * is good for one renewal and a few retries; a body without one falls back to the address.
 */
export const refreshLimiter = rateLimit({
  ...common,
  windowMs: 15 * 60_000,
  limit: 20,
  store: store('refresh'),
  keyGenerator: (req) => {
    const token = (req.body as { refreshToken?: unknown } | undefined)?.refreshToken;
    return typeof token === 'string' && token.length >= 20
      ? createHash('sha256').update(token).digest('hex').slice(0, 32)
      : byAddress(req);
  },
  message: { error: { code: 'rate_limited', message: 'Too many tries, try again in a few minutes' } },
});

/** The invite's public web page: per address, so codes can't be tried at speed. */
export const invitePageLimiter = rateLimit({
  ...common,
  windowMs: 15 * 60_000,
  limit: 120,
  store: store('invite-page'),
  message: 'Too many tries. Try again in a few minutes.',
});

/** Wren: per user, it costs money. */
export const aiLimiter = rateLimit({
  ...common,
  windowMs: 60 * 60_000,
  limit: 60,
  store: store('ai'),
  keyGenerator: (req) => req.userId ?? byAddress(req),
  message: { error: { code: 'rate_limited', message: 'Wren needs a break, try again in a bit' } },
});

/** What Shortcuts handed the app (`/v1/captures`): per user, so one account can't skew the auto-logging alerts. */
export const captureLimiter = rateLimit({
  ...common,
  windowMs: 60 * 60_000,
  limit: 60,
  store: store('captures'),
  keyGenerator: (req) => req.userId ?? byAddress(req),
  message: { error: { code: 'rate_limited', message: 'Too many, try again later' } },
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
  keyGenerator: (req) => req.userId ?? byAddress(req),
  message: { error: { code: 'rate_limited', message: 'Too many invite tries, try again in a few minutes' } },
});
