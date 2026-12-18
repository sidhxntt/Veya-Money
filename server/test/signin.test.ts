import { createHash, generateKeyPairSync } from 'node:crypto';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { config } from '../src/config.js';
import { prisma } from '../src/lib/db.js';
import { unseal } from '../src/lib/seal.js';
import { api, signIn, uuid } from './helpers.js';

// Apple's and Google's public keys are swapped for a local key, so tokens signed here verify for real.
const keys = vi.hoisted(() => ({ privateKey: null as unknown as CryptoKey }));
vi.mock('jose', async (original) => {
  const jose = await original<typeof import('jose')>();
  const { publicKey, privateKey } = await jose.generateKeyPair('RS256');
  const jwk = { ...(await jose.exportJWK(publicKey)), kid: 'test', alg: 'RS256' };
  keys.privateKey = privateKey as CryptoKey;
  return { ...jose, createRemoteJWKSet: () => jose.createLocalJWKSet({ keys: [jwk] }) };
});
const { SignJWT } = await import('jose');

const sha = (s: string) => createHash('sha256').update(s).digest('hex');
const appleToken = (claims: Record<string, unknown>, aud = config.APPLE_BUNDLE_ID) =>
  new SignJWT(claims).setProtectedHeader({ alg: 'RS256', kid: 'test' }).setIssuer('https://appleid.apple.com')
    .setAudience(aud).setSubject(String(claims.sub ?? uuid())).setIssuedAt().setExpirationTime('5m').sign(keys.privateKey);
const googleToken = (claims: Record<string, unknown>, aud = 'ios-client.apps.googleusercontent.com') =>
  new SignJWT(claims).setProtectedHeader({ alg: 'RS256', kid: 'test' }).setIssuer('https://accounts.google.com')
    .setAudience(aud).setSubject(String(claims.sub ?? uuid())).setIssuedAt().setExpirationTime('5m').sign(keys.privateKey);

const saved = { ...config };
afterEach(() => {
  Object.assign(config, saved);
  vi.unstubAllGlobals();
});

describe('Sign in with Apple', () => {
  it('creates an account and keeps the email', async () => {
    const sub = `apple-${uuid()}`;
    const token = await appleToken({ sub, email: 'a@privaterelay.appleid.com', email_verified: 'true' });
    const res = await api().post('/v1/auth/apple').send({ identityToken: token, name: 'Aarav' }).expect(200);
    expect(res.body).toMatchObject({ isNew: true, user: { name: 'Aarav', email: 'a@privaterelay.appleid.com', hasApple: true } });
    const again = await api().post('/v1/auth/apple').send({ identityToken: await appleToken({ sub }) }).expect(200);
    expect(again.body).toMatchObject({ isNew: false, user: { id: res.body.user.id } });
  });

  it('checks the nonce when one is sent, and can require it', async () => {
    const nonce = 'raw-nonce-123456';
    const good = await appleToken({ nonce: sha(nonce) });
    await api().post('/v1/auth/apple').send({ identityToken: good, nonce }).expect(200);
    await api().post('/v1/auth/apple').send({ identityToken: good, nonce: 'someone-elses-nonce' }).expect(401);
    config.APPLE_REQUIRE_NONCE = true;
    await api().post('/v1/auth/apple').send({ identityToken: await appleToken({}) }).expect(400);
  });

  it('links Apple to an account, so Continue with Apple opens it', async () => {
    const { auth, userId } = await signIn();
    const sub = `apple-${uuid()}`;
    const linked = await api().post('/v1/me/link/apple').set(auth).send({ identityToken: await appleToken({ sub }) }).expect(200);
    expect(linked.body.user).toMatchObject({ id: userId, hasApple: true });
    const res = await api().post('/v1/auth/apple').send({ identityToken: await appleToken({ sub }) }).expect(200);
    expect(res.body).toMatchObject({ isNew: false, user: { id: userId } });
    // The same Apple Account can't go on a second account.
    const other = await signIn();
    await api().post('/v1/me/link/apple').set(other.auth).send({ identityToken: await appleToken({ sub }) }).expect(409);
  });

  it('merges an Apple account into this one when asked', async () => {
    // B: signed up with Apple, with a payment, its own settings and a group.
    const sub = `apple-${uuid()}`;
    const b = await api().post('/v1/auth/apple').send({ identityToken: await appleToken({ sub }), name: 'Aarav' }).expect(200);
    const bAuth = { Authorization: `Bearer ${b.body.accessToken as string}` };
    await api().post('/v1/sync/push').set(bAuth).send({ changes: [
      { entity: 'txn', id: 'b-txn', op: 'upsert', data: { total: 5000, kind: 'expense', title: 'Chai' } },
      { entity: 'settings', id: 'me', op: 'upsert', data: { from: 'b' } },
    ] }).expect(200);
    const groupId = uuid();
    await api().post('/v1/groups').set(bAuth).send({ id: groupId, myMemberId: uuid(), name: 'Goa' }).expect(201);

    // A: another account, linking that Apple Account.
    const a = await signIn();
    await api().post('/v1/sync/push').set(a.auth).send({ changes: [{ entity: 'settings', id: 'me', op: 'upsert', data: { from: 'a' } }] }).expect(200);
    const refused = await api().post('/v1/me/link/apple').set(a.auth).send({ identityToken: await appleToken({ sub }) }).expect(409);
    expect(refused.body.error).toMatchObject({ code: 'apple_in_use', details: { canMerge: true } });
    await api().post('/v1/me/link/apple').set(a.auth).send({ identityToken: await appleToken({ sub }), merge: true }).expect(200);

    const pulled = await api().get('/v1/sync/pull?since=0').set(a.auth).expect(200);
    const live = (pulled.body.changes as { entity: string; id: string; data: { from?: string }; deleted: boolean }[]).filter((c) => !c.deleted);
    expect(live.find((c) => c.entity === 'txn' && c.id === 'b-txn')).toBeTruthy();
    expect(live.find((c) => c.entity === 'settings')?.data.from).toBe('a');
    const groups = await api().get('/v1/groups').set(a.auth).expect(200);
    expect(groups.body.groups.map((g: { id: string }) => g.id)).toContain(groupId);
    // B is gone (signed out everywhere), and Continue with Apple opens A.
    await api().get('/v1/me').set(bAuth).expect(401);
    const again = await api().post('/v1/auth/apple').send({ identityToken: await appleToken({ sub }) }).expect(200);
    expect(again.body.user.id).toBe(a.userId);
  });

  it('merging combines both account lists, balances and deleted SMS; the kept plan stays (edge case O7)', async () => {
    const sub = `apple-${uuid()}`;
    const b = await api().post('/v1/auth/apple').send({ identityToken: await appleToken({ sub }), name: 'Aarav' }).expect(200);
    const bAuth = { Authorization: `Bearer ${b.body.accessToken as string}` };
    await api().post('/v1/sync/push').set(bAuth).send({ changes: [
      { entity: 'settings', id: 'me', op: 'upsert', data: {
        notifyBills: false,
        ownAccounts: [{ bank: 'icici', digits: '1111', kind: 'creditCard' }, { bank: 'hdfc', digits: '0937', kind: 'savings' }],
        accountBalances: { 'icici-1111': { amount: 500000, day: 2, monthsAgo: 0 }, 'hdfc-0937': { amount: 1, day: 1, monthsAgo: 0 } },
        deletedAlerts: { bbb: '2026-12-02T00:00:00Z' },
      } },
      { entity: 'plan', id: 'me', op: 'upsert', data: { from: 'b' } },
    ] }).expect(200);

    const a = await signIn();
    await api().post('/v1/sync/push').set(a.auth).send({ changes: [
      { entity: 'settings', id: 'me', op: 'upsert', data: {
        notifyBills: true,
        ownAccounts: [{ bank: 'hdfc', digits: '0937', kind: 'savings' }],
        accountBalances: { 'hdfc-0937': { amount: 1200000, day: 3, monthsAgo: 0 } },
        deletedAlerts: { aaa: '2026-12-01T00:00:00Z' },
      } },
      { entity: 'plan', id: 'me', op: 'upsert', data: { from: 'a' } },
    ] }).expect(200);
    await api().post('/v1/me/link/apple').set(a.auth).send({ identityToken: await appleToken({ sub }), merge: true }).expect(200);

    const pulled = await api().get('/v1/sync/pull?since=0').set(a.auth).expect(200);
    type Row = { entity: string; id: string; deleted: boolean; data: Record<string, any> };
    const live = (pulled.body.changes as Row[]).filter((c) => !c.deleted);
    const settings = live.find((c) => c.entity === 'settings')!.data;
    expect(settings.notifyBills).toBe(true);
    expect(settings.ownAccounts.map((x: { digits: string }) => x.digits)).toEqual(['0937', '1111']);
    expect(settings.accountBalances['icici-1111'].amount).toBe(500000);
    expect(settings.accountBalances['hdfc-0937'].amount).toBe(1200000);
    expect(Object.keys(settings.deletedAlerts).sort()).toEqual(['aaa', 'bbb']);
    expect(live.find((c) => c.entity === 'plan')!.data.from).toBe('a');
  });

  it("won't merge two accounts that are in the same group", async () => {
    const sub = `apple-${uuid()}`;
    const b = await api().post('/v1/auth/apple').send({ identityToken: await appleToken({ sub }) }).expect(200);
    const bAuth = { Authorization: `Bearer ${b.body.accessToken as string}` };
    const groupId = uuid();
    await api().post('/v1/groups').set(bAuth).send({ id: groupId, myMemberId: uuid(), name: 'Flat' }).expect(201);
    const a = await signIn();
    const invite = await api().post(`/v1/groups/${groupId}/invites`).set(bAuth).expect(201);
    await api().post(`/v1/invites/${invite.body.code as string}/accept`).set(a.auth).send({}).expect(201);
    const res = await api().post('/v1/me/link/apple').set(a.auth).send({ identityToken: await appleToken({ sub }), merge: true }).expect(409);
    expect(res.body.error.code).toBe('merge_shared_group');
  });

  it('rejects a token made for another app', async () => {
    await api().post('/v1/auth/apple').send({ identityToken: await appleToken({}, 'com.someone.else') }).expect(401);
  });

  it('swaps the code for a refresh token, seals it, and revokes it when the account is deleted', async () => {
    const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
    Object.assign(config, {
      APPLE_TEAM_ID: 'TEAM123456', APPLE_SIGNIN_KEY_ID: 'KEY1234567',
      APPLE_SIGNIN_KEY: privateKey.export({ type: 'pkcs8', format: 'pem' }).toString(),
    });
    const calls: { url: string; body: URLSearchParams }[] = [];
    vi.stubGlobal('fetch', vi.fn(async (url: string, init: RequestInit) => {
      calls.push({ url, body: new URLSearchParams(String(init.body)) });
      return new Response(JSON.stringify(url.endsWith('/auth/token') ? { refresh_token: 'apple-refresh-1' } : {}), { status: 200 });
    }));

    const res = await api().post('/v1/auth/apple')
      .send({ identityToken: await appleToken({}), authorizationCode: 'one-time-code-xyz' }).expect(200);
    expect(calls[0]!.url).toBe('https://appleid.apple.com/auth/token');
    expect(calls[0]!.body.get('code')).toBe('one-time-code-xyz');
    expect(calls[0]!.body.get('client_secret')!.split('.')).toHaveLength(3);
    const row = await prisma.user.findUniqueOrThrow({ where: { id: res.body.user.id } });
    expect(row.appleRefreshToken).not.toContain('apple-refresh-1');
    expect(unseal(row.appleRefreshToken!)).toBe('apple-refresh-1');

    await api().delete('/v1/me').set({ Authorization: `Bearer ${res.body.accessToken}` }).expect(200);
    const revoke = calls.find((c) => c.url.endsWith('/auth/revoke'));
    expect(revoke?.body.get('token')).toBe('apple-refresh-1');
  });
});

describe('Google sign-in', () => {
  it('says it is not set up without a client id', async () => {
    await api().post('/v1/auth/google').send({ idToken: await googleToken({}) }).expect(503);
  });

  it('signs in with a token for your client id only', async () => {
    config.GOOGLE_CLIENT_IDS = 'web.apps.googleusercontent.com, ios-client.apps.googleusercontent.com';
    const sub = `g-${uuid()}`;
    const res = await api().post('/v1/auth/google')
      .send({ idToken: await googleToken({ sub, email: 'aarav@gmail.com', email_verified: true, name: 'Aarav K' }) }).expect(200);
    expect(res.body).toMatchObject({ isNew: true, user: { name: 'Aarav K', email: 'aarav@gmail.com', hasGoogle: true } });
    await api().post('/v1/auth/google').send({ idToken: await googleToken({ sub }, 'other-app') }).expect(401);
  });

  it('checks the nonce when one is sent', async () => {
    config.GOOGLE_CLIENT_IDS = 'ios-client.apps.googleusercontent.com';
    const token = await googleToken({ nonce: 'raw-nonce-123456' });
    await api().post('/v1/auth/google').send({ idToken: token, nonce: 'raw-nonce-123456' }).expect(200);
    await api().post('/v1/auth/google').send({ idToken: token, nonce: 'someone-elses-nonce' }).expect(401);
  });

  it('links Google to an account, so Continue with Google opens it', async () => {
    config.GOOGLE_CLIENT_IDS = 'ios-client.apps.googleusercontent.com';
    const { auth, userId } = await signIn();
    const sub = `g-${uuid()}`;
    const linked = await api().post('/v1/me/link/google').set(auth).send({ idToken: await googleToken({ sub, email: 'a@gmail.com' }) }).expect(200);
    expect(linked.body.user).toMatchObject({ id: userId, hasGoogle: true, email: 'a@gmail.com' });
    const res = await api().post('/v1/auth/google').send({ idToken: await googleToken({ sub }) }).expect(200);
    expect(res.body).toMatchObject({ isNew: false, user: { id: userId } });
    const other = await signIn();
    await api().post('/v1/me/link/google').set(other.auth).send({ idToken: await googleToken({ sub }) }).expect(409);
  });
});
