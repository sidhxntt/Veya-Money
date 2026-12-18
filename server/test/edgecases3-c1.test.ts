import { describe, expect, it } from 'vitest';
import { prisma } from '../src/lib/db.js';
import { apportion, pairwise } from '../src/services/balances.js';
import { api, signIn, uuid } from './helpers.js';

/** Group expenses and settle-ups, from "Veya Money: deeper edge cases"; the ids in each name are its rows. */

async function flat(names: string[] = ['Bilal']) {
  const owner = await signIn(undefined, 'Asha');
  const g = uuid();
  const mine = uuid();
  const others = names.map((name) => ({ id: uuid(), name }));
  await api().post('/v1/groups').set(owner.auth).send({ id: g, myMemberId: mine, name: 'Flat', members: others }).expect(201);
  return { owner, g, mine, others: others.map((o) => o.id) };
}

describe('GE4: several payers, debts not simplified', () => {
  it('rounds each part down and hands out the leftover rupees, so the parts add up to the share', () => {
    // ₹100 owed to three people who paid ₹100 each: ₹34, ₹33, ₹33 (whole rupees), never ₹33.33.
    const parts = apportion(10_000, [{ memberId: 'a', amount: 10_000 }, { memberId: 'b', amount: 10_000 }, { memberId: 'c', amount: 10_000 }]);
    expect([...parts.values()]).toEqual([3_400, 3_300, 3_300]);
    // The biggest remainder gets the rupee first, then whoever paid more.
    const uneven = apportion(1_000, [{ memberId: 'a', amount: 100 }, { memberId: 'b', amount: 200 }]);
    expect(Object.fromEntries(uneven)).toEqual({ a: 300, b: 700 });
  });

  it('owes exactly each share across the payers', () => {
    const debts = pairwise([{
      payers: [{ memberId: 'a', amount: 70_000 }, { memberId: 'b', amount: 30_000 }],
      splits: [{ memberId: 'a', amount: 33_400 }, { memberId: 'b', amount: 33_300 }, { memberId: 'c', amount: 33_300 }],
    }], []);
    const fromC = debts.filter((d) => d.from === 'c').reduce((s, d) => s + d.amount, 0);
    expect(fromC).toBe(33_300);
    expect(debts.every((d) => d.amount % 100 === 0)).toBe(true);
  });

  it('copes with amounts in the hundreds of crores without losing a paisa', () => {
    const parts = apportion(9_999_999_900, [{ memberId: 'a', amount: 9_999_999_900 }, { memberId: 'b', amount: 100 }]);
    expect([...parts.values()].reduce((s, v) => s + v, 0)).toBe(9_999_999_900);
  });
});

describe('GE11: group amounts are whole rupees', () => {
  it('turns down an expense, a split or a settle-up with paise in it', async () => {
    const { owner, g, mine, others: [bilal] } = await flat();
    const base = { title: 'Chai', spentOn: '2026-12-01' };
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({
      ...base, id: uuid(), amount: 10_050, payers: [{ memberId: mine, amount: 10_050 }], splits: [{ memberId: mine, amount: 10_050 }],
    }).expect(400);
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({
      ...base, id: uuid(), amount: 10_000, payers: [{ memberId: mine, amount: 10_000 }],
      splits: [{ memberId: mine, amount: 5_050 }, { memberId: bilal, amount: 4_950 }],
    }).expect(400);
    await api().post(`/v1/groups/${g}/settlements`).set(owner.auth).send({ id: uuid(), fromMember: bilal, toMember: mine, amount: 150 }).expect(400);
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({
      ...base, id: uuid(), amount: 10_000, payers: [{ memberId: mine, amount: 10_000 }],
      splits: [{ memberId: mine, amount: 5_000 }, { memberId: bilal, amount: 5_000 }],
    }).expect(201);
  });
});

describe('GE9: paid on behalf goes up as one request', () => {
  it('saves both halves together, or neither', async () => {
    const { owner, g, mine, others: [bilal, chitra] } = await flat(['Bilal', 'Chitra']);
    const first = uuid();
    const second = uuid();
    const res = await api().post(`/v1/groups/${g}/settlements`).set(owner.auth).send({
      id: first, fromMember: bilal, toMember: chitra, amount: 50_000, note: 'Paid by Asha', extra: { kind: 'onBehalf' },
      pair: { id: second, fromMember: mine, toMember: bilal, amount: 50_000, note: `pair:${first}`, extra: { kind: 'onBehalf' } },
    }).expect(201);
    expect(res.body.pair.id).toBe(second);
    expect(await prisma.settlement.count({ where: { groupId: g } })).toBe(2);
    // Sent again (the reply was lost): the same two, nothing doubled.
    await api().post(`/v1/groups/${g}/settlements`).set(owner.auth).send({
      id: first, fromMember: bilal, toMember: chitra, amount: 50_000,
      pair: { id: second, fromMember: mine, toMember: bilal, amount: 50_000, note: `pair:${first}` },
    }).expect(200);
    expect(await prisma.settlement.count({ where: { groupId: g } })).toBe(2);
    // A pair whose second half names someone outside the group: neither half is saved.
    const lone = uuid();
    await api().post(`/v1/groups/${g}/settlements`).set(owner.auth).send({
      id: lone, fromMember: bilal, toMember: chitra, amount: 10_000,
      pair: { id: uuid(), fromMember: mine, toMember: uuid(), amount: 10_000, note: `pair:${lone}` },
    }).expect(400);
    expect(await prisma.settlement.findUnique({ where: { id: lone } })).toBeNull();
  });
});

describe('GE8: deleted settle-ups are kept for 30 days', () => {
  it('lists a deleted settle-up and brings it back, with its pair', async () => {
    const { owner, g, mine, others: [bilal, chitra] } = await flat(['Bilal', 'Chitra']);
    const first = uuid();
    const second = uuid();
    await api().post(`/v1/groups/${g}/settlements`).set(owner.auth).send({
      id: first, fromMember: bilal, toMember: chitra, amount: 20_000,
      pair: { id: second, fromMember: mine, toMember: bilal, amount: 20_000, note: `pair:${first}` },
    }).expect(201);
    await api().delete(`/v1/groups/${g}/settlements/${first}`).set(owner.auth).expect(200);
    await api().delete(`/v1/groups/${g}/settlements/${second}`).set(owner.auth).expect(200);
    const listed = await api().get(`/v1/groups/${g}/deleted`).set(owner.auth).expect(200);
    // One line for the pair: bringing back either brings back both.
    expect(listed.body.settlements).toHaveLength(1);
    expect(listed.body.settlements[0]).toMatchObject({ id: first, from: 'Bilal', to: 'Chitra', amount: 20_000 });
    await api().post(`/v1/groups/${g}/settlements/${first}/restore`).set(owner.auth).expect(200);
    expect(await prisma.settlement.count({ where: { groupId: g, deleted: false } })).toBe(2);
    const nets = await prisma.groupMember.findMany({ where: { groupId: g }, select: { id: true, net: true } });
    expect(Number(nets.find((n) => n.id === mine)!.net)).toBe(20_000);
    // Older than 30 days: gone for good.
    await api().delete(`/v1/groups/${g}/settlements/${first}`).set(owner.auth).expect(200);
    await prisma.settlement.update({ where: { id: first }, data: { updatedAt: new Date(Date.now() - 31 * 86_400_000) } });
    await api().post(`/v1/groups/${g}/settlements/${first}/restore`).set(owner.auth).expect(404);
  });
});

describe('GE15: who did what, a year on', () => {
  it('keeps the name with the expense, the settle-up and the history', async () => {
    const { owner, g, mine, others: [bilal] } = await flat();
    const e = uuid();
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({
      id: e, title: 'Rent', amount: 20_000, spentOn: '2026-12-01',
      payers: [{ memberId: mine, amount: 20_000 }], splits: [{ memberId: mine, amount: 10_000 }, { memberId: bilal, amount: 10_000 }],
    }).expect(201);
    await api().post(`/v1/groups/${g}/settlements`).set(owner.auth).send({ id: uuid(), fromMember: bilal, toMember: mine, amount: 10_000 }).expect(201);
    const changes = await api().get(`/v1/groups/${g}/changes`).set(owner.auth).expect(200);
    expect(changes.body.expenses[0].createdByName).toBe('Asha');
    expect(changes.body.settlements[0].createdByName).toBe('Asha');
    // Asha's account goes (the row stays for the balances, with no account on it): the history still says Asha.
    const reader = await signIn(undefined, 'Bilal');
    await prisma.groupMember.update({ where: { id: bilal }, data: { userId: reader.userId } });
    await prisma.groupMember.update({ where: { id: mine }, data: { userId: null, role: 'deleted' } });
    const history = await api().get(`/v1/groups/${g}/activity`).set(reader.auth).expect(200);
    const added = history.body.events.find((x: { kind: string }) => x.kind === 'expense.added');
    expect(added.actorName).toBe('Asha');
  });
});

describe('GE14: the owner deletes a group while a member has changes not sent', () => {
  it("says the group is gone with a code of its own, so the phone keeps what it hadn't sent", async () => {
    const { owner, g, mine } = await flat();
    const member = await signIn(undefined, 'Bilal');
    const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    const joined = await api().post(`/v1/invites/${inv.body.code}/accept`).set(member.auth).send({}).expect(201);
    // Only the owner deletes; anyone else leaves.
    await api().delete(`/v1/groups/${g}`).set(member.auth).expect(403);
    await api().delete(`/v1/groups/${g}`).set(owner.auth).expect(200);
    const late = await api().post(`/v1/groups/${g}/expenses`).set(member.auth).send({
      id: uuid(), title: 'Milk', amount: 5_000, spentOn: '2026-12-01',
      payers: [{ memberId: joined.body.memberId, amount: 5_000 }], splits: [{ memberId: mine, amount: 5_000 }],
    }).expect(404);
    expect(late.body.error.code).toBe('group_gone');
  });
});
