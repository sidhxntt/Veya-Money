import { describe, expect, it } from 'vitest';
import { prisma } from '../src/lib/db.js';
import { day } from '../src/lib/validate.js';
import { remindsItself, withoutAmounts } from '../src/worker/push.js';
import { UPI_PATTERN } from '../src/routes/upi.js';
import { api, signIn, uuid } from './helpers.js';

/** Edge cases from the second review ("Veya Money: deeper edge cases"); the ids in each name are its rows. */

const equalExpense = (id: string, amount: number, payer: string, among: string[]) => {
  const each = Math.floor(amount / among.length);
  return {
    id, title: 'Dinner', amount, spentOn: '2026-12-01',
    payers: [{ memberId: payer, amount }],
    splits: among.map((memberId, i) => ({ memberId, amount: i === 0 ? amount - each * (among.length - 1) : each })),
  };
};

async function group(owner: Awaited<ReturnType<typeof signIn>>, others: { id: string; name: string; phone?: string; upi?: string }[]) {
  const g = uuid();
  const mine = uuid();
  await api().post('/v1/groups').set(owner.auth).send({ id: g, myMemberId: mine, name: 'Flat', members: others }).expect(201);
  return { g, mine };
}

describe('groups: people', () => {
  it('GP2: taking someone out of a place gives the place back the name and contact it had', async () => {
    const owner = await signIn(undefined, 'Asha');
    const joiner = await signIn(undefined, 'Ravi Kumar');
    const ravi = uuid();
    const { g } = await group(owner, [{ id: ravi, name: 'Ravi (flat)', phone: '9000000001' }]);
    const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(joiner.auth).send({ memberId: ravi }).expect(201);
    await api().post(`/v1/groups/${g}/members/${ravi}/unclaim`).set(owner.auth).expect(200);
    const row = await prisma.groupMember.findUniqueOrThrow({ where: { id: ravi } });
    expect(row.userId).toBeNull();
    expect(row.name).toBe('Ravi (flat)');
    expect(row.phone).toBe('9000000001');
    // The group's own link went with them, so the person taken out can't walk straight back in.
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(joiner.auth).send({}).expect(404);
  });

  it('GP4: accepting the same invite twice keeps one place', async () => {
    const owner = await signIn(undefined, 'Asha');
    const joiner = await signIn(undefined, 'Bilal');
    const { g } = await group(owner, []);
    const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    const both = await Promise.all([
      api().post(`/v1/invites/${inv.body.code}/accept`).set(joiner.auth).send({}),
      api().post(`/v1/invites/${inv.body.code}/accept`).set(joiner.auth).send({}),
    ]);
    expect(both.every((r) => r.status === 200 || r.status === 201)).toBe(true);
    expect(await prisma.groupMember.count({ where: { groupId: g, userId: joiner.userId } })).toBe(1);
  });

  it('GP11: a group stops at 100 people', async () => {
    const owner = await signIn(undefined, 'Asha');
    const { g } = await group(owner, Array.from({ length: 99 }, (_, i) => ({ id: uuid(), name: `P${i}` })));
    const res = await api().post(`/v1/groups/${g}/members`).set(owner.auth).send({ id: uuid(), name: 'One more' });
    expect(res.status).toBe(400);
    expect(res.body.error.message).toContain('100');
  });

  it('GE5: two expenses saved at the same moment both count in the balances', async () => {
    const owner = await signIn(undefined, 'Asha');
    const other = uuid();
    const { g, mine } = await group(owner, [{ id: other, name: 'Bo' }]);
    await Promise.all(Array.from({ length: 6 }, () =>
      api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send(equalExpense(uuid(), 100_000, mine, [mine, other])).expect(201)));
    const b = await api().get(`/v1/groups/${g}/balances`).set(owner.auth).expect(200);
    const net = Object.fromEntries(b.body.members.map((x: { memberId: string; net: number }) => [x.memberId, x.net]));
    expect(net[mine]).toBe(300_000);
    expect(net[other]).toBe(-300_000);
    const stored = await prisma.groupMember.findUniqueOrThrow({ where: { id: mine } });
    expect(Number(stored.net)).toBe(300_000);
  });
});

describe('deleting an account', () => {
  it('AC7, GP8: a settled place is closed, and a group nobody can open any more is removed', async () => {
    const owner = await signIn(undefined, 'Asha');
    const stay = await signIn(undefined, 'Bilal');
    const { g: alone } = await group(owner, [{ id: uuid(), name: 'Typed in', phone: '9000000002' }]);
    const { g: shared, mine } = await group(owner, []);
    const inv = await api().post(`/v1/groups/${shared}/invites`).set(owner.auth).expect(201);
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(stay.auth).send({}).expect(201);
    await api().delete('/v1/me').set(owner.auth).expect(200);
    expect(await prisma.group.count({ where: { id: alone } })).toBe(0);
    expect(await prisma.group.count({ where: { id: shared } })).toBe(1);
    const place = await prisma.groupMember.findUniqueOrThrow({ where: { id: mine } });
    expect(place.name).toBe('Deleted user');
    expect(place.leftAt).not.toBeNull();
  });
});

describe('small rules', () => {
  it('DT3: a day past the end of its month becomes the last day of that month', () => {
    expect(day.parse('2026-02-31')).toBe('2026-02-28');
    expect(day.parse('2028-02-30')).toBe('2028-02-29');
    expect(day.parse('2026-04-31')).toBe('2026-04-30');
    expect(day.parse('2026-12-18')).toBe('2026-12-18');
    expect(day.safeParse('2026-13-01').success).toBe(false);
  });

  it('LP3: a push for someone who hides amounts carries no figure', () => {
    expect(withoutAmounts('Asha paid Ravi ₹1,200 for Dinner')).toBe('Asha paid Ravi ₹••• for Dinner');
    expect(withoutAmounts('₹45,000.50 · tap to mark it paid')).toBe('₹••• · tap to mark it paid');
    expect(withoutAmounts('Asha added you')).toBe('Asha added you');
  });

  it('RP6: a phone that has not opened since the bill changed gets the reminder from the server', () => {
    const opened = new Date(Date.now() - 2 * 24 * 3600_000);
    const device = { localReminders: true, updatedAt: opened };
    expect(remindsItself(device, 'Bills', opened.getTime() - 1000)).toBe(true);
    expect(remindsItself(device, 'Bills', opened.getTime() + 1000)).toBe(false);
  });

  it('UP4: a UPI handle may carry digits', () => {
    for (const ok of ['asha@okhdfcbank', 'asha.k-1@ybl', '9876543210@paytm', 'asha@kotak811', 'shop@axis.b']) expect(UPI_PATTERN.test(ok)).toBe(true);
    for (const bad of ['asha', 'asha@', '@ybl', 'asha@1bank', 'a b@ybl']) expect(UPI_PATTERN.test(bad)).toBe(false);
  });

  it('SV7: a full sync push fits, and something far too large gets a clear 413', async () => {
    const s = await signIn();
    const note = 'x'.repeat(3000);
    const changes = Array.from({ length: 500 }, () => ({ entity: 'txn', id: uuid(), op: 'upsert', data: { total: 100, kind: 'expense', note } }));
    const ok = await api().post('/v1/sync/push').set(s.auth).send({ changes });
    expect(ok.status).toBe(200);
    const big = await api().patch('/v1/me').set(s.auth).send({ name: 'x'.repeat(2_000_000) });
    expect(big.status).toBe(413);
    expect(big.body.error.code).toBe('too_large');
  });

  it('SY3: two phones saving the same record from the same version: one wins, the other is told', async () => {
    const s = await signIn();
    const id = uuid();
    const first = await api().post('/v1/sync/push').set(s.auth).send({ changes: [{ entity: 'txn', id, op: 'upsert', data: { total: 100, kind: 'expense' } }] }).expect(200);
    const base = first.body.applied[0].version as number;
    const push = (total: number) => api().post('/v1/sync/push').set(s.auth)
      .send({ changes: [{ entity: 'txn', id, op: 'upsert', baseVersion: base, data: { total, kind: 'expense' } }] });
    const both = await Promise.all([push(200), push(300)]);
    expect(both.map((r) => r.body.applied.length).sort()).toEqual([0, 1]);
    expect(both.map((r) => r.body.conflicts.length).sort()).toEqual([0, 1]);
  });
});
