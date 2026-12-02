import { afterEach, describe, expect, it, vi } from 'vitest';
import { config, productionProblems } from '../src/config.js';
import { api, signIn, uuid } from './helpers.js';

const saved = { ...config };
afterEach(() => {
  Object.assign(config, saved);
  vi.unstubAllGlobals();
});

describe('request ids', () => {
  it('every reply carries one, the caller\'s if it sent a sensible one', async () => {
    const fresh = await api().get('/health').expect(200);
    expect(fresh.headers['x-request-id']).toMatch(/^[\w-]{8,64}$/);
    const given = await api().get('/health').set('X-Request-Id', 'ios-1234abcd').expect(200);
    expect(given.headers['x-request-id']).toBe('ios-1234abcd');
    const junk = await api().get('/health').set('X-Request-Id', '<script>').expect(200);
    expect(junk.headers['x-request-id']).not.toBe('<script>');
  });
});

describe('CORS', () => {
  it('sends no CORS headers unless origins are listed (the app is native)', async () => {
    const res = await api().get('/health').set('Origin', 'https://evil.example').expect(200);
    expect(res.headers['access-control-allow-origin']).toBeUndefined();
  });
});

describe('production settings', () => {
  it('refuses the development secret, a wildcard origin, the dev code and the local storage keys', () => {
    const problems = productionProblems({
      ...config, JWT_SECRET: 'dev-only-secret-change-me-0123456789abcdef', CORS_ORIGIN: '*', OTP_DEV_CODE: '123456',
      S3_ACCESS_KEY: 'veyamoney', S3_SECRET_KEY: 'veyamoney-secret',
    });
    expect(problems).toHaveLength(4);
    expect(productionProblems({
      ...config, JWT_SECRET: 'f'.repeat(64), CORS_ORIGIN: '', OTP_DEV_CODE: undefined, S3_ACCESS_KEY: 'AKIA', S3_SECRET_KEY: 'x',
    })).toEqual([]);
  });
});

describe('app config', () => {
  it('tells the app the oldest version allowed and which features are on, before sign-in', async () => {
    config.MIN_APP_VERSION = '1.2';
    config.FEATURE_INVITES = false;
    const res = await api().get('/v1/app/config').expect(200);
    expect(res.body).toMatchObject({ minimumVersion: '1.2', features: { wren: true, invites: false } });
  });

  it('switching a feature off turns it off on the server too', async () => {
    const s = await signIn();
    const g = uuid();
    await api().post('/v1/groups').set(s.auth).send({ id: g, myMemberId: uuid(), name: 'Trip' }).expect(201);
    config.FEATURE_INVITES = false;
    await api().post(`/v1/groups/${g}/invites`).set(s.auth).expect(503);

    config.ANTHROPIC_API_KEY = 'test-key';
    config.FEATURE_WREN = false;
    const fetch = vi.fn();
    vi.stubGlobal('fetch', fetch);
    await api().post('/v1/ai/chat').set(s.auth).send({ messages: [{ role: 'user', content: 'Hi' }] }).expect(503);
    expect(fetch).not.toHaveBeenCalled();
  });
});

describe('admin', () => {
  it("doesn't exist without ADMIN_TOKEN, and needs the exact token", async () => {
    config.ADMIN_TOKEN = undefined;
    await api().get(`/admin/users/${uuid()}`).expect(404);
    config.ADMIN_TOKEN = 'a'.repeat(40);
    await api().get(`/admin/users/${uuid()}`).expect(401);
    await api().get(`/admin/users/${uuid()}`).set('Authorization', `Bearer ${'b'.repeat(40)}`).expect(401);
  });

  it('shows one account at a glance', async () => {
    config.ADMIN_TOKEN = 'a'.repeat(40);
    const admin = { Authorization: `Bearer ${'a'.repeat(40)}` };
    const s = await signIn(undefined, 'Aarav');
    await api().post('/v1/sync/push').set(s.auth).send({ changes: [{ entity: 'txn', id: 't1', op: 'upsert', data: { total: 100, kind: 'expense' } }] }).expect(200);
    await api().post('/v1/groups').set(s.auth).send({ id: uuid(), myMemberId: uuid(), name: 'Flat' }).expect(201);
    const res = await api().get(`/admin/users/${s.userId}`).set(admin).expect(200);
    expect(res.body).toMatchObject({ user: { id: s.userId, name: 'Aarav' }, sessions: 1, records: { txn: 1 } });
    expect(res.body.groups).toEqual([expect.objectContaining({ name: 'Flat', role: 'owner', net: 0 })]);
    await api().get(`/admin/users/${uuid()}`).set(admin).expect(404);
  });

  it('says background jobs need Redis when there is none', async () => {
    config.ADMIN_TOKEN = 'a'.repeat(40);
    await api().get('/admin/jobs').set('Authorization', `Bearer ${'a'.repeat(40)}`).expect(503);
  });
});

describe('metrics', () => {
  it('counts requests by route pattern (never real ids), and needs the token once one is set', async () => {
    const s = await signIn();
    await api().get(`/v1/groups/${uuid()}`).set(s.auth);
    const open = await api().get('/metrics').expect(200);
    expect(open.headers['content-type']).toContain('text/plain');
    expect(open.text).toContain('veyamoney_http_requests_total{method="GET",route="/v1/groups/:groupId"');
    expect(open.text).toContain('veyamoney_db_pool_connections{state="total"}');
    expect(open.text).toContain('veyamoney_process_resident_memory_bytes');

    config.METRICS_TOKEN = 'm'.repeat(24);
    await api().get('/metrics').expect(401);
    await api().get('/metrics').set('Authorization', `Bearer ${'m'.repeat(24)}`).expect(200);
  });
});
