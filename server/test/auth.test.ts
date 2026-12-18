import { afterEach, describe, expect, it, vi } from 'vitest';
import { config, productionProblems } from '../src/config.js';
import { prisma } from '../src/lib/db.js';
import { demoPhone } from '../src/lib/demoSeed.js';
import { logger } from '../src/lib/logger.js';
import { api, newPhone, signIn } from './helpers.js';

const saved = { ...config };
afterEach(() => {
  Object.assign(config, saved);
  vi.restoreAllMocks();
});

describe('development sign-in', () => {
  it('signs up with a number and marks the account new, then signs back in to the same account', async () => {
    const s = await signIn();
    expect(s.body.isNew).toBe(true);
    expect(s.body.user.phone).toMatch(/^\+91\d{10}$/);
    expect(s.body).toMatchObject({ accessToken: expect.any(String), refreshToken: expect.any(String), expiresIn: expect.any(Number) });
    await api().get('/v1/me').set(s.auth).expect(200);
    const again = await signIn(s.phone);
    expect(again.body.isNew).toBe(false);
    expect(again.userId).toBe(s.userId);
  });

  it('accepts 10-digit, +91 and spaced numbers as the same person, and refuses a bad one', async () => {
    const s = await signIn();
    const spaced = `+91 ${s.phone.slice(0, 5)} ${s.phone.slice(5)}`;
    const again = await signIn(spaced);
    expect(again.userId).toBe(s.userId);
    await api().post('/v1/auth/dev').send({ phone: '12345' }).expect(400);
  });

  it('with no number, signs in to the seeded demo account', async () => {
    const res = await api().post('/v1/auth/dev').expect(200);
    expect(res.body.user.phone).toBe(demoPhone());
    expect(res.body.isNew).toBe(false);
    const again = await api().post('/v1/auth/dev').send({ deviceName: 'iPhone 17' }).expect(200);
    expect(again.body.user.id).toBe(res.body.user.id);
  });

  it("doesn't exist when DEV_SIGN_IN is off, or in production", async () => {
    config.DEV_SIGN_IN = false;
    const off = await api().post('/v1/auth/dev').send({ phone: newPhone() }).expect(404);
    expect(off.body.error.code).toBe('not_found');
    config.DEV_SIGN_IN = true;
    config.NODE_ENV = 'production';
    await api().post('/v1/auth/dev').send({ phone: newPhone() }).expect(404);
  });

  it('is refused by the production check when on', () => {
    expect(productionProblems({ ...config, DEV_SIGN_IN: true }).join()).toContain('DEV_SIGN_IN');
    expect(productionProblems({ ...config, DEV_SIGN_IN: false }).join()).not.toContain('DEV_SIGN_IN');
  });

  it('logs the user id, never the phone number', async () => {
    const lines: string[] = [];
    for (const level of ['trace', 'debug', 'info', 'warn', 'error', 'fatal'] as const) {
      vi.spyOn(logger, level).mockImplementation(((...args: unknown[]) => { lines.push(JSON.stringify(args)); }) as never);
    }
    const phone = newPhone();
    const s = await signIn(phone);
    expect(lines.some((l) => l.includes(s.userId))).toBe(true);
    expect(lines.join('\n')).not.toContain(phone);
  });
});

describe('auth', () => {
  it('needs a token for /v1 routes', async () => {
    await api().get('/v1/me').expect(401);
    await api().get('/v1/me').set({ Authorization: 'Bearer nope' }).expect(401);
  });

  it('rotates refresh tokens and signs out everywhere when an old one is replayed', async () => {
    const s = await signIn();
    const r1 = await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(200);
    expect(r1.body.refreshToken).not.toBe(s.refreshToken);
    // The phone uses its new access token: it has the reply, so the first refresh token is retired.
    await api().get('/v1/me').set({ Authorization: `Bearer ${r1.body.accessToken}` }).expect(200);
    // Past the grace period, replaying the first token looks like theft: every session is revoked.
    await prisma.session.updateMany({
      where: { userId: s.userId },
      data: { rotatedAt: new Date(Date.now() - (config.REFRESH_REUSE_GRACE_SECONDS + 5) * 1000) },
    });
    await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(401);
    await api().post('/v1/auth/refresh').send({ refreshToken: r1.body.refreshToken }).expect(401);
    // Access tokens from those sessions stop working straight away too.
    await api().get('/v1/me').set({ Authorization: `Bearer ${r1.body.accessToken}` }).expect(401);
  });

  // A7: the phone sent its refresh token, the server rotated it, and the reply never arrived (iOS suspended
  // the app, or the connection dropped). Sending the same token again soon after is that phone retrying,
  // not a thief: it gets a fresh pair and nobody is signed out.
  it('takes the previous refresh token again within the grace period', async () => {
    const s = await signIn();
    const lost = await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(200);
    const retry = await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(200);
    // The same refresh token comes back: a retry mints nothing new, so a stolen copy can't fork the session.
    expect(retry.body.refreshToken).toBe(lost.body.refreshToken);
    await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(200);
    expect(await prisma.session.count({ where: { userId: s.userId } })).toBe(1);
    await api().get('/v1/me').set({ Authorization: `Bearer ${retry.body.accessToken}` }).expect(200);
    // The retried pair keeps working, and so does the session's next rotation.
    const next = await api().post('/v1/auth/refresh').send({ refreshToken: retry.body.refreshToken }).expect(200);
    await api().get('/v1/me').set({ Authorization: `Bearer ${next.body.accessToken}` }).expect(200);
  });

  // AC9: the reply to a refresh never reached the phone, and the app was closed before it could retry. Hours
  // later it sends the token it still has. Nothing was ever used from the refresh it missed, so it's the same
  // phone: it gets the pair that refresh issued, and nobody is signed out.
  it('takes the previous refresh token again, however late, while the new one was never used', async () => {
    const s = await signIn();
    const lost = await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(200);
    await prisma.session.updateMany({ where: { userId: s.userId }, data: { rotatedAt: new Date(Date.now() - 6 * 3600_000) } });
    const retry = await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(200);
    expect(retry.body.refreshToken).toBe(lost.body.refreshToken);
    await api().get('/v1/me').set({ Authorization: `Bearer ${retry.body.accessToken}` }).expect(200);
    // Now the phone has shown it holds the new pair: the old token is a replay.
    await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(401);
  });

  it('logs out', async () => {
    const s = await signIn();
    await api().post('/v1/auth/logout').set(s.auth).send({}).expect(200);
    await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(401);
    await api().get('/v1/me').set(s.auth).expect(401);
  });
});

describe('me', () => {
  it('updates name, UPI and gender, and checks the UPI format', async () => {
    const s = await signIn();
    const res = await api().patch('/v1/me').set(s.auth).send({ name: 'Meera', upi: 'meera@okaxis', gender: 'female' }).expect(200);
    expect(res.body.user).toMatchObject({ name: 'Meera', upi: 'meera@okaxis', gender: 'female' });
    await api().patch('/v1/me').set(s.auth).send({ upi: 'not a upi' }).expect(400);
  });

  it('keeps age as a birth year, checks the range, and clears it', async () => {
    const s = await signIn();
    const year = new Date().getUTCFullYear();
    const res = await api().patch('/v1/me').set(s.auth).send({ birthYear: year - 26 }).expect(200);
    expect(res.body.user.birthYear).toBe(year - 26);
    await api().patch('/v1/me').set(s.auth).send({ birthYear: year - 10 }).expect(400);
    await api().patch('/v1/me').set(s.auth).send({ birthYear: year - 120 }).expect(400);
    const cleared = await api().patch('/v1/me').set(s.auth).send({ birthYear: null }).expect(200);
    expect(cleared.body.user.birthYear).toBeNull();
  });
});
