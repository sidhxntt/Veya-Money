import { describe, expect, it } from 'vitest';
import { runDailyReminders } from '../src/worker/reminders.js';
import { api, signIn } from './helpers.js';

describe('health and plumbing', () => {
  it('reports the database as up', async () => {
    const res = await api().get('/health').expect(200);
    expect(res.body).toMatchObject({ status: 'ok', db: 'ok', redis: 'off' });
  });

  it('answers unknown routes with a JSON 404', async () => {
    const res = await api().get('/v1/nope').expect(404);
    expect(res.body.error.code).toBe('not_found');
  });

  it('answers bad JSON with a 400', async () => {
    const res = await api().post('/v1/auth/otp/request').set('content-type', 'application/json').send('{"phone":');
    expect(res.status).toBe(400);
  });
});

describe('devices and uploads', () => {
  it('registers a push token and moves it to whoever signs in on that phone', async () => {
    const a = await signIn();
    const b = await signIn();
    const token = 'ab'.repeat(32);
    await api().post('/v1/devices').set(a.auth).send({ token }).expect(201);
    await api().post('/v1/devices').set(b.auth).send({ token, environment: 'sandbox' }).expect(201);
    await api().post('/v1/devices').set(a.auth).send({ token: 'not-hex' }).expect(400);
  });

  it('hands out an upload URL under your own folder, and guards other people\'s receipts', async () => {
    const a = await signIn();
    const b = await signIn();
    const up = await api().post('/v1/uploads').set(a.auth).send({ contentType: 'image/jpeg' }).expect(201);
    expect(up.body.key).toMatch(new RegExp(`^receipts/${a.userId}/[0-9a-f-]{36}\\.jpg$`));
    expect(up.body.uploadUrl).toContain('X-Amz-Signature');
    await api().get(`/v1/uploads/url?key=${encodeURIComponent(up.body.key)}`).set(a.auth).expect(200);
    await api().get(`/v1/uploads/url?key=${encodeURIComponent(up.body.key)}`).set(b.auth).expect(403);
  });

  it('Veya AI says it is not set up when there is no key', async () => {
    const a = await signIn();
    await api().post('/v1/ai/chat').set(a.auth).send({ messages: [{ role: 'user', content: 'How am I doing?' }] }).expect(503);
  });
});

describe('daily reminders', () => {
  it('finds unpaid bills due today or in 3 days, in India time', async () => {
    const s = await signIn();
    await api().post('/v1/sync/push').set(s.auth).send({
      changes: [
        { entity: 'bill', id: 'today', op: 'upsert', data: { name: 'Rent', amount: 2_500_000, due: 12, paid: false } },
        { entity: 'bill', id: 'soon', op: 'upsert', data: { name: 'Fibre', amount: 118_000, due: 15, paid: false } },
        { entity: 'bill', id: 'paid', op: 'upsert', data: { name: 'Power', amount: 184_000, due: 12, paid: true } },
        { entity: 'emi', id: 'emi', op: 'upsert', data: { name: 'Bike', amount: 420_000, day: 15, monthsLeft: 3 } },
        { entity: 'emi', id: 'done', op: 'upsert', data: { name: 'Phone', amount: 300_000, day: 12, monthsLeft: 0 } },
      ],
    }).expect(200);
    // 11:00 pm UTC on 11 Nov is already 12 Nov in India.
    const due = (await runDailyReminders(new Date('2026-11-11T23:00:00Z'))).filter((d) => d.userId === s.userId);
    expect(due.map((d) => `${d.id}:${d.when}`).sort()).toEqual(['emi:soon', 'soon:soon', 'today:today']);
  });

  it('a bill due on the 31st reminds on the 30th in November', async () => {
    const s = await signIn();
    await api().post('/v1/sync/push').set(s.auth).send({ changes: [{ entity: 'bill', id: 'eom', op: 'upsert', data: { name: 'Card', amount: 100, due: 31 } }] }).expect(200);
    const due = (await runDailyReminders(new Date('2026-11-30T04:00:00Z'))).filter((d) => d.userId === s.userId);
    expect(due).toEqual([expect.objectContaining({ id: 'eom', when: 'today' })]);
  });
});
