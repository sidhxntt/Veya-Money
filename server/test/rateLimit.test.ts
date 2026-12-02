import express from 'express';
import request from 'supertest';
import { afterEach, describe, expect, it, vi } from 'vitest';

// Limiters are off in tests, so this loads them with `isTest` false on a tiny app of its own.
afterEach(() => {
  vi.doUnmock('../src/config.js');
  vi.resetModules();
});

describe('invite rate limit', () => {
  it('lets each person open or accept 30 invites per 15 minutes', async () => {
    vi.resetModules();
    vi.doMock('../src/config.js', async (original) => ({ ...(await original<typeof import('../src/config.js')>()), isTest: false }));
    const { inviteLimiter } = await import('../src/middleware/rateLimit.js');
    const app = express();
    app.use((req, _res, next) => {
      req.userId = String(req.headers['x-user']);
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
