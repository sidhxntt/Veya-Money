import { describe, expect, it } from 'vitest';
import { prisma } from '../src/lib/db.js';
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
    const res = await api().post('/v1/auth/dev').set('content-type', 'application/json').send('{"phone":');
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
    const up = await api().post('/v1/uploads').set(a.auth).send({ contentType: 'image/jpeg', size: 123_456 }).expect(201);
    expect(up.body.key).toMatch(new RegExp(`^receipts/${a.userId}/[0-9a-f-]{36}\\.jpg$`));
    expect(up.body.uploadUrl).toContain('X-Amz-Signature');
    await api().get(`/v1/uploads/url?key=${encodeURIComponent(up.body.key)}`).set(a.auth).expect(200);
    await api().get(`/v1/uploads/url?key=${encodeURIComponent(up.body.key)}`).set(b.auth).expect(403);
  });

  it('signs the file size into the upload URL, and takes 1 byte to 10 MB', async () => {
    const a = await signIn();
    const up = await api().post('/v1/uploads').set(a.auth).send({ contentType: 'image/png', size: 2048 }).expect(201);
    expect(up.body.size).toBe(2048);
    const signed = new URL(up.body.uploadUrl).searchParams.get('X-Amz-SignedHeaders') ?? '';
    expect(signed.split(';')).toContain('content-length');

    await api().post('/v1/uploads').set(a.auth).send({ contentType: 'image/png', size: 10 * 1024 * 1024 }).expect(201);
    await api().post('/v1/uploads').set(a.auth).send({ contentType: 'image/png' }).expect(400);
    await api().post('/v1/uploads').set(a.auth).send({ contentType: 'image/png', size: 0 }).expect(400);
    await api().post('/v1/uploads').set(a.auth).send({ contentType: 'image/png', size: 1.5 }).expect(400);
    const big = await api().post('/v1/uploads').set(a.auth).send({ contentType: 'image/png', size: 10 * 1024 * 1024 + 1 }).expect(400);
    expect(JSON.stringify(big.body.error.details)).toContain('up to 10 MB');
  });

  it('Wren says it is not set up when there is no key', async () => {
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

  it('a bill paid last month is due again this month, and not again in the month it was paid', async () => {
    const s = await signIn();
    const paid = (forMonth?: string) => ({ name: 'Rent', amount: 100, due: 2, paid: true, ...(forMonth ? { forMonth } : {}) });
    await api().post('/v1/sync/push').set(s.auth).send({
      changes: [
        { entity: 'bill', id: 'december', op: 'upsert', data: paid('2026-12') },
        { entity: 'bill', id: 'january', op: 'upsert', data: paid('2027-01') },
        { entity: 'bill', id: 'older-app', op: 'upsert', data: paid() },
        { entity: 'emi', id: 'emi', op: 'upsert', data: { name: 'Bike', amount: 100, day: 2, monthsLeft: 2, paidThisMonth: true, forMonth: '2026-12' } },
      ],
    }).expect(200);
    await prisma.record.updateMany({ where: { userId: s.userId, id: 'older-app' }, data: { updatedAt: new Date('2026-12-03T06:00:00Z') } });
    const on = async (day: string) =>
      (await runDailyReminders(new Date(`${day}T04:00:00Z`))).filter((d) => d.userId === s.userId).map((d) => `${d.id}:${d.when}`).sort();
    expect(await on('2026-12-02')).toEqual([]);
    // 30 December: what's due on 2 January is in January.
    expect(await on('2026-12-30')).toEqual(['december:soon', 'emi:soon', 'older-app:soon']);
    expect(await on('2027-01-02')).toEqual(['december:today', 'emi:today', 'older-app:today']);
  });

  it('a quarterly, yearly or one-off bill reminds only in its own months, and a skipped one not that month (S10, S6)', async () => {
    const s = await signIn();
    const bill = (repeats: string, extra: Record<string, unknown> = {}) => ({ name: repeats, amount: 100, due: 5, repeats, ...extra });
    await api().post('/v1/sync/push').set(s.auth).send({
      changes: [
        { entity: 'bill', id: 'monthly', op: 'upsert', data: bill('Monthly') },
        { entity: 'bill', id: 'quarterly', op: 'upsert', data: bill('Quarterly', { fromMonth: '2026-10' }) },
        { entity: 'bill', id: 'yearly', op: 'upsert', data: bill('Yearly', { fromMonth: '2026-03' }) },
        { entity: 'bill', id: 'once', op: 'upsert', data: bill('Once', { fromMonth: '2027-01' }) },
        { entity: 'bill', id: 'older-app', op: 'upsert', data: bill('Yearly') },
        { entity: 'bill', id: 'skipped', op: 'upsert', data: bill('Monthly', { skipped: true, forMonth: '2027-01' }) },
        { entity: 'emi', id: 'holiday', op: 'upsert', data: { name: 'Bike', amount: 100, day: 5, monthsLeft: 4, skipped: true, forMonth: '2027-01' } },
      ],
    }).expect(200);
    const on = async (day: string) =>
      (await runDailyReminders(new Date(`${day}T04:00:00Z`))).filter((d) => d.userId === s.userId).map((d) => d.id).sort();
    // January: October's quarterly is due again, the one-off is due, the skipped two aren't; March's yearly isn't.
    expect(await on('2027-01-05')).toEqual(['monthly', 'older-app', 'once', 'quarterly']);
    // February: neither the quarterly nor the one-off; the skips were for January.
    expect(await on('2027-02-05')).toEqual(['holiday', 'monthly', 'older-app', 'skipped']);
    // March: the yearly's month.
    expect(await on('2027-03-05')).toEqual(['holiday', 'monthly', 'older-app', 'skipped', 'yearly']);
  });

  it('a bill due on the 31st reminds on the 30th in November', async () => {
    const s = await signIn();
    await api().post('/v1/sync/push').set(s.auth).send({ changes: [{ entity: 'bill', id: 'eom', op: 'upsert', data: { name: 'Card', amount: 100, due: 31 } }] }).expect(200);
    const due = (await runDailyReminders(new Date('2026-11-30T04:00:00Z'))).filter((d) => d.userId === s.userId);
    expect(due).toEqual([expect.objectContaining({ id: 'eom', when: 'today' })]);
  });

  it('reads bills a page at a time and finds the same ones', async () => {
    const s = await signIn();
    const changes = Array.from({ length: 7 }, (_, i) => ({
      entity: i % 2 ? 'emi' : 'bill', id: `p${i}`, op: 'upsert',
      data: i % 2 ? { name: `EMI ${i}`, amount: 100, day: 12, monthsLeft: 2 } : { name: `Bill ${i}`, amount: 100, due: 12 },
    }));
    await api().post('/v1/sync/push').set(s.auth).send({ changes }).expect(200);
    const when = new Date('2026-11-12T04:00:00Z');
    const mine = (due: Awaited<ReturnType<typeof runDailyReminders>>) => due.filter((d) => d.userId === s.userId).map((d) => d.id).sort();
    const all = await runDailyReminders(when);
    expect(mine(all)).toEqual(['p0', 'p1', 'p2', 'p3', 'p4', 'p5', 'p6']);
    // Pages of 2 and 3 see every row exactly once, across every user.
    for (const size of [2, 3]) {
      const paged = await runDailyReminders(when, size);
      expect(mine(paged)).toEqual(mine(all));
      expect(paged.length).toBe(all.length);
    }
  });
});
