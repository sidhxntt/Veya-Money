import { randomUUID } from 'node:crypto';
import express from 'express';
import request from 'supertest';
import { afterEach, describe, expect, it, vi } from 'vitest';

// Limiters are off in tests, so this loads them with `isTest` false on a tiny app of its own. They count in memory
// here; with TEST_REDIS_URL set (a throwaway Redis, e.g. redis://redis:6379/15) they count in Redis, as in production.
const redisUrl = process.env.TEST_REDIS_URL;
let quit: (() => Promise<unknown>) | undefined;

async function loadLimiters() {
  vi.resetModules();
  vi.doMock('../src/config.js', async (original) => {
    const real = await original<typeof import('../src/config.js')>();
    return { ...real, isTest: false, config: redisUrl ? { ...real.config, REDIS_URL: redisUrl } : real.config };
  });
  const limiters = await import('../src/middleware/rateLimit.js');
  const { redis } = await import('../src/lib/queue.js');
  quit = redis ? () => redis.quit() : undefined;
  return limiters;
}

afterEach(async () => {
  await quit?.();
  quit = undefined;
  vi.doUnmock('../src/config.js');
  vi.resetModules();
});

// Fresh people each run, so counts a Redis store kept from an earlier run don't carry over.
const run = randomUUID().slice(0, 8);

describe('invite rate limit', () => {
  it('lets each person open or accept 30 invites per 15 minutes', async () => {
    const { inviteLimiter } = await loadLimiters();
    const app = express();
    app.use((req, _res, next) => {
      req.userId = `${run}-${String(req.headers['x-user'])}`;
      next();
    });
    app.get('/v1/invites/:code', inviteLimiter, (_req, res) => { res.json({ ok: true }); });
    app.post('/v1/invites/:code/accept', inviteLimiter, (_req, res) => { res.json({ ok: true }); });

    for (let i = 0; i < 15; i++) {
      await request(app).get(`/v1/invites/CODE${i}`).set('x-user', 'a').expect(200);
      await request(app).post(`/v1/invites/CODE${i}/accept`).set('x-user', 'a').expect(200);
    }
    const blocked = await request(app).get('/v1/invites/NEXT2345').set('x-user', 'a').expect(429);
    expect(blocked.body.error).toEqual({ code: 'rate_limited', message: 'Too many invite tries, try again in a few minutes' });
    // Counted per person, not per connection.
    await request(app).get('/v1/invites/NEXT2345').set('x-user', 'b').expect(200);
  });
});

describe('rate limit settings', () => {
  it('every limiter passes express-rate-limit\'s own checks (IPv6 keys, options)', async () => {
    const logged: unknown[] = [];
    const spies = [vi.spyOn(console, 'error'), vi.spyOn(console, 'warn')].map((s) => s.mockImplementation((...args) => { logged.push(args); }));
    try {
      const limiters = await loadLimiters();
      const app = express();
      app.use(express.json());
      app.use((req, res, next) => {
        if (req.headers['x-user']) req.userId = `${run}-${String(req.headers['x-user'])}`;
        res.locals.opener = req.userId ?? null;
        next();
      });
      for (const [name, limiter] of Object.entries(limiters)) app.post(`/${name}`, limiter, (_req, res) => { res.json({ ok: true }); });

      for (const [name, limiter] of Object.entries(limiters)) {
        const res = await request(app).post(`/${name}`).set('x-user', 'c').send({ refreshToken: `${run}-refresh-token-long-enough` }).expect(200);
        if (name !== 'opensLimiter') expect(res.headers.ratelimit, name).toBeDefined();
        await request(app).post(`/${name}`).send({}).expect(200); // keyed by address
        await limiter.resetKey('127.0.0.1'); // so a Redis store doesn't keep this run's count for the next
      }
      expect(logged).toEqual([]);
    } finally {
      spies.forEach((s) => s.mockRestore());
    }
  });
});
