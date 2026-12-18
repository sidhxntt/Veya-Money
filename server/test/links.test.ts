import { afterEach, describe, expect, it } from 'vitest';
import { config } from '../src/config.js';
import { api, signIn, uuid } from './helpers.js';

const saved = { ...config };
afterEach(() => { Object.assign(config, saved); });

describe('invite links', () => {
  it('serves the app-links file once the team id is set', async () => {
    await api().get('/.well-known/apple-app-site-association').expect(404);
    config.APPLE_TEAM_ID = 'NQ55M2U74M';
    const res = await api().get('/.well-known/apple-app-site-association').expect(200);
    expect(res.headers['content-type']).toContain('application/json');
    expect(JSON.parse(res.text).applinks.details[0].appIDs).toEqual(['NQ55M2U74M.in.veyastudio.veyamoney']);
  });

  it('gives an https link when the domain is set, and a page for people without the app', async () => {
    config.APP_LINK_DOMAIN = 'veyamoney.example.in';
    const s = await signIn();
    const gid = uuid();
    await api().post('/v1/groups').set(s.auth).send({ id: gid, myMemberId: uuid(), name: 'Goa <trip>' }).expect(201);
    const inv = await api().post(`/v1/groups/${gid}/invites`).set(s.auth).expect(201);
    expect(inv.body.url).toBe(`https://veyamoney.example.in/invite/${inv.body.code}`);

    const page = await api().get(`/invite/${inv.body.code}`).expect(200);
    expect(page.headers['content-type']).toContain('text/html');
    // The group's name is on the page, never in its title (a link's preview shows the title: GP15).
    expect(page.text).toContain('<h1 class="vm-name">Goa &lt;trip&gt;</h1>');
    expect(page.text).toMatch(/<title>[^<]*on Veya Money<\/title>/);
    expect(page.text.match(/<title>([^<]*)<\/title>/)?.[1]).not.toContain('Goa');
    // In another app's browser the open button is often blocked: the code can be copied (GP16).
    expect(page.text).toContain(`data-code="${inv.body.code}"`);
    expect(page.text).toContain('Copy the code');
    expect(page.text).toContain(`veyamoney://invite/${inv.body.code}`);
    // Who's in already, as a count and avatars: never a name.
    expect(page.text).toContain('1 joined');
    const gone = await api().get('/invite/NOPE2345').expect(200);
    expect(gone.text).toContain('This invite has expired');
  });
});

describe('UPI check', () => {
  it('checks the format and says it is not verified with a bank yet', async () => {
    const s = await signIn();
    const ok = await api().post('/v1/upi/verify').set(s.auth).send({ upi: 'aarav.k@okhdfc' }).expect(200);
    expect(ok.body).toMatchObject({ valid: true, verified: false, name: null });
    const bad = await api().post('/v1/upi/verify').set(s.auth).send({ upi: 'aarav' }).expect(200);
    expect(bad.body.valid).toBe(false);
  });
});

describe('extras', () => {
  it('syncs the Invest answers', async () => {
    const s = await signIn();
    await api().post('/v1/sync/push').set(s.auth)
      .send({ changes: [{ entity: 'invest', id: 'me', op: 'upsert', data: { picks: { income: 1, drop: 2 } } }] }).expect(200);
    // Not valid: skipped and listed as rejected, and the stored answers stay.
    const bad = await api().post('/v1/sync/push').set(s.auth)
      .send({ changes: [{ entity: 'invest', id: 'me', op: 'upsert', data: { picks: { income: 'lots' } } }] }).expect(200);
    expect(bad.body.rejected).toMatchObject([{ entity: 'invest', id: 'me' }]);
    const pulled = await api().get('/v1/sync/pull?since=0').set(s.auth).expect(200);
    expect(pulled.body.changes.find((c: { entity: string }) => c.entity === 'invest').data.picks).toEqual({ income: 1, drop: 2 });
  });

  it('keeps the financial picture as the user\'s own record', async () => {
    const s = await signIn();
    const picture = {
      holdings: { equityFunds: { amount: 25_000_000, date: '2026-12-01T00:00:00Z' } },
      holdingsAsked: '2026-12-01T00:00:00Z',
      loans: { emi1: { amount: 30_000_000, rate: 9.5, date: '2026-12-01T00:00:00Z' } },
      corrections: { income: { amount: 8_000_000, date: '2026-12-01T00:00:00Z' } },
      retireAge: 55,
    };
    await api().post('/v1/sync/push').set(s.auth)
      .send({ changes: [{ entity: 'picture', id: 'me', op: 'upsert', data: picture }] }).expect(200);
    const pulled = await api().get('/v1/sync/pull').set(s.auth).expect(200);
    const row = pulled.body.changes.find((c: { entity: string }) => c.entity === 'picture');
    expect(row.data).toMatchObject(picture);
    // Money stays whole paise; a rate can't be silly. Each is turned down on its own (C12), and the kept copy
    // stays as it was.
    for (const data of [{ holdings: { gold: { amount: 10.5 } } }, { loans: { a: { amount: 100, rate: 400 } } }]) {
      const res = await api().post('/v1/sync/push').set(s.auth)
        .send({ changes: [{ entity: 'picture', id: 'me', op: 'upsert', data }] }).expect(200);
      expect(res.body.rejected).toEqual([expect.objectContaining({ entity: 'picture', id: 'me' })]);
    }
    const after = await api().get('/v1/sync/pull').set(s.auth).expect(200);
    expect(after.body.changes.find((c: { entity: string }) => c.entity === 'picture').data).toMatchObject(picture);
    // Someone else never sees it.
    const other = await signIn();
    const theirs = await api().get('/v1/sync/pull').set(other.auth).expect(200);
    expect(theirs.body.changes.some((c: { entity: string }) => c.entity === 'picture')).toBe(false);
  });

  it('queues a test push in development', async () => {
    const s = await signIn();
    const res = await api().post('/v1/devices/test').set(s.auth).expect(200);
    expect(res.body).toMatchObject({ queued: true, devices: 0, apns: false });
  });
});
