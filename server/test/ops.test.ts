import { afterEach, describe, expect, it, vi } from 'vitest';
import { config, productionProblems, shortcutGuides } from '../src/config.js';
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
  it('refuses the development secret, a wildcard origin, development sign-in and the local storage keys', () => {
    const problems = productionProblems({
      ...config, JWT_SECRET: 'dev-only-secret-change-me-0123456789abcdef', CORS_ORIGIN: '*', DEV_SIGN_IN: true,
      S3_ACCESS_KEY: 'veyamoney', S3_SECRET_KEY: 'veyamoney-secret',
    });
    expect(problems).toHaveLength(4);
    expect(productionProblems({
      ...config, JWT_SECRET: 'f'.repeat(64), CORS_ORIGIN: '', DEV_SIGN_IN: false, S3_ACCESS_KEY: 'AKIA', S3_SECRET_KEY: 'x',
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

  it('passes on changes to the Shortcuts setup guides, and counts signed-in opens by iOS version', async () => {
    expect((await api().get('/v1/app/config').expect(200)).body.guides).toEqual({});
    config.SHORTCUT_GUIDES = { smsRs: { link: null, note: 'iOS 28 moved Automation into the shortcut.' }, email: { maxIOS: 27, name: 'Bank emails' } };
    const s = await signIn();
    const res = await api().get('/v1/app/config').set(s.auth).set('X-iOS-Version', '28.1.2').expect(200);
    expect(res.body.guides).toEqual(config.SHORTCUT_GUIDES);
    // Not signed in, or a made-up token: answered, but not counted.
    await api().get('/v1/app/config').set('X-iOS-Version', '28.3').expect(200);
    await api().get('/v1/app/config').set('Authorization', 'Bearer nope').set('X-iOS-Version', '28.3').expect(200);
    const metrics = await api().get('/metrics').expect(200);
    expect(metrics.text).toMatch(/veyamoney_app_opens_total\{ios="28.1"\} [1-9]/);
    expect(metrics.text).not.toContain('veyamoney_app_opens_total{ios="28.3"}');
  });

  it('refuses SHORTCUT_GUIDES that aren\'t JSON, name an unknown guide, or link somewhere other than iCloud', async () => {
    const check = (value: string) => shortcutGuides.safeParse(value).success;
    expect(check('{"smsINR":{"link":"https://www.icloud.com/shortcuts/ce19d3c35c674a3591bb4d4a8725dc0e"}}')).toBe(true);
    expect(check('not json')).toBe(false);
    expect(check('{"sms":{"note":"x"}}')).toBe(false);
    expect(check('{"smsRs":{"link":"https://evil.example/shortcuts/ce19d3c35c674a3591bb4d4a8725dc0e"}}')).toBe(false);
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

describe('captures', () => {
  it('counts what Shortcuts hands the app by channel and iOS version, and keeps nothing else', async () => {
    const s = await signIn();
    await api().post('/v1/captures').set(s.auth).set('X-iOS-Version', '27.2').send({ channel: 'sms' }).expect(204);
    await api().post('/v1/captures').set(s.auth).set('X-iOS-Version', 'banana').send({ channel: 'email', count: 3 }).expect(204);
    await api().post('/v1/captures').set(s.auth).send({ channel: 'sms', count: 0 }).expect(400);
    await api().post('/v1/captures').set(s.auth).send({ channel: 'fax' }).expect(400);
    await api().post('/v1/captures').send({ channel: 'sms' }).expect(401);
    const metrics = await api().get('/metrics').expect(200);
    expect(metrics.text).toMatch(/veyamoney_captures_total\{channel="sms",ios="27.2"\} [1-9]/);
    expect(metrics.text).toMatch(/veyamoney_captures_total\{channel="email",ios="other"\} [1-9]/);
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
