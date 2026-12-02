import * as Sentry from '@sentry/node';
import { afterAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { config } from '../src/config.js';
import { prisma } from '../src/lib/db.js';
import { initSentry, scrubBreadcrumb, scrubEvent } from '../src/lib/sentry.js';
import { api, signIn } from './helpers.js';

type SentEvent = { tags?: Record<string, string>; user?: Record<string, unknown>; request?: Record<string, unknown>; exception?: unknown };

// Envelopes go here instead of the network: header line, then item header / item payload pairs.
const sent: SentEvent[] = [];
const transport = (options: Parameters<typeof Sentry.createTransport>[0]) =>
  Sentry.createTransport(options, async (req) => {
    const body = typeof req.body === 'string' ? req.body : new TextDecoder().decode(req.body);
    const lines = body.split('\n').filter(Boolean);
    for (let i = 1; i < lines.length; i += 2) {
      if (JSON.parse(lines[i]!).type === 'event') sent.push(JSON.parse(lines[i + 1]!));
    }
    return { statusCode: 200 };
  });

const flushed = async () => { await Sentry.flush(2000); return sent; };

describe('Sentry', () => {
  // Spies below fail one call, then pass through to Prisma (restoring them would unbind Prisma's methods).
  beforeEach(() => { sent.length = 0; });
  afterAll(async () => { await Sentry.close(1000); });

  it('does nothing without SENTRY_DSN', async () => {
    expect(config.SENTRY_DSN).toBeUndefined();
    expect(initSentry('api')).toBe(false);
    expect(Sentry.isInitialized()).toBe(false);
    const s = await signIn();
    vi.spyOn(prisma.user, 'findUnique').mockRejectedValueOnce(new Error('database fell over'));
    await api().get('/v1/me').set(s.auth).expect(500);
  });

  it('reports a thrown route error once, tagged with the request id, route and user id, and nothing personal', async () => {
    expect(initSentry('api', { dsn: 'https://public@sentry.example.invalid/1', transport })).toBe(true);
    const s = await signIn();
    const token = s.auth.Authorization.slice(7);
    // Built at run time, so the stack's source lines (sent with every event) can't contain them.
    const name = ['Priya', 'Secretname'].join(' ');
    const phone = String(98765 * 100000 + 43210);
    vi.spyOn(prisma.user, 'update').mockRejectedValueOnce(new Error('database fell over'));
    const res = await api().patch(`/v1/me?phone=${phone}`).set(s.auth).set('X-Request-Id', 'test-req-0001')
      .set('Cookie', `session=${'secret'}-cookie`).send({ name }).expect(500);
    expect(res.body.error).toMatchObject({ code: 'internal', requestId: 'test-req-0001' });

    const events = await flushed();
    expect(events).toHaveLength(1);
    const event = events[0]!;
    expect(event.tags).toMatchObject({ request_id: 'test-req-0001', route: '/v1/me', service: 'api', method: 'PATCH' });
    expect(event.user).toEqual({ id: s.userId });
    const raw = JSON.stringify(event);
    expect(raw).toContain('database fell over');
    for (const secret of [name, token, 'session=secret', phone, s.phone]) expect(raw).not.toContain(secret);
    // Apart from the stack (its source lines are this file's code) and the package list, no headers or cookies.
    const outsideStack = JSON.stringify({ ...event, exception: undefined, modules: undefined }).toLowerCase();
    for (const word of ['authorization', 'bearer', 'cookie']) expect(outsideStack).not.toContain(word);
    expect(event.request?.data).toBeUndefined();
    expect(event.request?.headers).toBeUndefined();
  });

  it('sends nothing for expected 4xx replies', async () => {
    const s = await signIn();
    await api().get('/v1/no-such-thing').set(s.auth).expect(404);
    await api().patch('/v1/me').set(s.auth).send({ birthYear: 1800 }).expect(400);
    await api().get('/v1/me').expect(401);
    await api().post('/v1/groups').set(s.auth).set('Content-Type', 'application/json').send('{bad json').expect(400);
    expect(await flushed()).toHaveLength(0);
  });

  it('drops breadcrumbs carrying bodies and strips query strings', () => {
    expect(scrubBreadcrumb({ category: 'http', data: { url: 'https://api.example/x?token=abc', request_body: '{}' } })).toBeNull();
    expect(scrubBreadcrumb({ category: 'console', message: 'Priya' })).toBeNull();
    expect(scrubBreadcrumb({ category: 'http', data: { url: 'https://s3.example/k?X-Amz-Signature=abc', 'http.query': 'a=1', status_code: 200 } }))
      .toEqual({ category: 'http', data: { url: 'https://s3.example/k', status_code: 200 } });
  });

  it("cuts the query's arguments out of Prisma's error messages", () => {
    const value = 'Invalid `prisma.user.update()` invocation:\n\n{ data: { name: "Priya" } }\n\nArgument `name` is invalid.';
    const event = scrubEvent({ type: undefined, exception: { values: [{ type: 'PrismaClientValidationError', value }] } });
    expect(event.exception?.values?.[0]?.value).toBe('Argument `name` is invalid.');
  });
});
