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
    expect(page.text).toContain('Join Goa &lt;trip&gt; on Veya Money');
    expect(page.text).toContain(`veyamoney://invite/${inv.body.code}`);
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

  it('queues a test push in development', async () => {
    const s = await signIn();
    const res = await api().post('/v1/devices/test').set(s.auth).expect(200);
    expect(res.body).toMatchObject({ queued: true, devices: 0, apns: false });
  });
});
