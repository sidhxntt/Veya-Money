import { describe, expect, it } from 'vitest';
import { api, newPhone, signIn } from './helpers.js';

describe('auth', () => {
  it('signs up with the dev OTP code and marks the account new', async () => {
    const s = await signIn();
    expect(s.body.isNew).toBe(true);
    expect(s.body.user.phone).toMatch(/^\+91\d{10}$/);
    const again = await signIn(s.phone);
    expect(again.body.isNew).toBe(false);
    expect(again.userId).toBe(s.userId);
  });

  it('rejects a wrong code with a message (400, so the app does not think its session ended)', async () => {
    const phone = newPhone();
    await api().post('/v1/auth/otp/request').send({ phone }).expect(200);
    const res = await api().post('/v1/auth/otp/verify').send({ phone, code: '000000' });
    expect(res.status).toBe(400);
    expect(res.body.error.message).toContain("isn't right");
  });

  it('accepts 10-digit, +91 and spaced numbers as the same person', async () => {
    const s = await signIn();
    const spaced = `+91 ${s.phone.slice(0, 5)} ${s.phone.slice(5)}`;
    const again = await signIn(spaced);
    expect(again.userId).toBe(s.userId);
  });

  it('needs a token for /v1 routes', async () => {
    await api().get('/v1/me').expect(401);
    await api().get('/v1/me').set({ Authorization: 'Bearer nope' }).expect(401);
  });

  it('rotates refresh tokens and signs out everywhere when an old one is replayed', async () => {
    const s = await signIn();
    const r1 = await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(200);
    expect(r1.body.refreshToken).not.toBe(s.refreshToken);
    // Replaying the first token looks like theft: every session is revoked.
    await api().post('/v1/auth/refresh').send({ refreshToken: s.refreshToken }).expect(401);
    await api().post('/v1/auth/refresh').send({ refreshToken: r1.body.refreshToken }).expect(401);
    // Access tokens from those sessions stop working straight away too.
    await api().get('/v1/me').set({ Authorization: `Bearer ${r1.body.accessToken}` }).expect(401);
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
