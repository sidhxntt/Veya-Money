import { describe, expect, it } from 'vitest';
import { prisma } from '../src/lib/db.js';
import { api, signIn, uuid } from './helpers.js';

/** A Splitwise group brought in with its history, in one request (SW1). */
describe('a new group with its history (SW1)', () => {
  const day = '2026-10-02';
  const people = () => ({ me: uuid(), priya: uuid(), rohan: uuid() });
  const expense = (title: string, amount: number, payer: string, split: Record<string, number>) => ({
    id: uuid(), title, amount, spentOn: day, category: 'food', note: 'From Splitwise',
    payers: [{ memberId: payer, amount }], splits: Object.entries(split).map(([memberId, a]) => ({ memberId, amount: a })),
  });

  it('creates the group, every expense and settle-up, and the balances, in one go', async () => {
    const aarav = await signIn(undefined, 'Aarav');
    const m = people();
    const id = uuid();
    const expenses = Array.from({ length: 300 }, (_, i) => expense(`Dinner ${i}`, 90_000, m.me, { [m.me]: 30_000, [m.priya]: 30_000, [m.rohan]: 30_000 }));
    const settlements = [{ id: uuid(), fromMember: m.priya, toMember: m.me, amount: 60_000, note: 'From Splitwise' }];
    const res = await api().post('/v1/groups').set(aarav.auth).send({
      id, myMemberId: m.me, name: 'Goa', members: [{ id: m.priya, name: 'Priya' }, { id: m.rohan, name: 'Rohan' }], expenses, settlements,
    }).expect(201);
    expect(res.body.imported.expenses).toHaveLength(300);
    expect(res.body.imported.settlements).toEqual([settlements[0]!.id]);
    const net = Object.fromEntries(res.body.balances.members.map((x: { memberId: string; net: number }) => [x.memberId, x.net]));
    // 300 dinners of ₹900, each split three ways, less Priya's ₹600 back.
    expect(net[m.me]).toBe(300 * 60_000 - 60_000);
    expect(net[m.priya]).toBe(-300 * 30_000 + 60_000);
    expect(net[m.rohan]).toBe(-300 * 30_000);
    expect(res.body.balances.total).toBe(300 * 90_000);
    expect(await prisma.expense.count({ where: { groupId: id } })).toBe(300);
    // One "added you" event, not one per row.
    expect(await prisma.groupEvent.count({ where: { groupId: id } })).toBe(1);

    // The same create sent again (the reply was lost on the way): nothing doubles, and it says what it holds.
    const again = await api().post('/v1/groups').set(aarav.auth).send({
      id, myMemberId: m.me, name: 'Goa', members: [{ id: m.priya, name: 'Priya' }, { id: m.rohan, name: 'Rohan' }], expenses, settlements,
    }).expect(200);
    expect(again.body.imported.expenses).toHaveLength(300);
    expect(await prisma.expense.count({ where: { groupId: id } })).toBe(300);
  });

  it('takes a history bigger than the usual 1 MB body', async () => {
    const aarav = await signIn();
    const m = people();
    const long = 'x'.repeat(400);
    const expenses = Array.from({ length: 3_000 }, (_, i) => ({
      ...expense(`Chai ${i}`, 3_000, m.priya, { [m.me]: 1_000, [m.priya]: 1_000, [m.rohan]: 1_000 }), note: long,
    }));
    const body = { id: uuid(), myMemberId: m.me, name: 'Office', members: [{ id: m.priya, name: 'Priya' }, { id: m.rohan, name: 'Rohan' }], expenses };
    expect(JSON.stringify(body).length).toBeGreaterThan(1_000_000);
    const res = await api().post('/v1/groups').set(aarav.auth).send(body).expect(201);
    expect(res.body.imported.expenses).toHaveLength(3_000);
  });

  it('turns the whole request down, writing nothing, when one row is wrong', async () => {
    const aarav = await signIn();
    const m = people();
    const id = uuid();
    const good = expense('Cab', 30_000, m.me, { [m.priya]: 30_000 });
    const bad = expense('Hotel', 50_000, m.me, { [m.priya]: 40_000 });
    const res = await api().post('/v1/groups').set(aarav.auth).send({
      id, myMemberId: m.me, name: 'Trip', members: [{ id: m.priya, name: 'Priya' }], expenses: [good, bad],
    });
    expect(res.status).toBe(400);
    expect(res.body.error.message).toContain('Hotel');
    expect(await prisma.group.count({ where: { id } })).toBe(0);

    const outsider = expense('Snacks', 10_000, m.me, { [uuid()]: 10_000 });
    const res2 = await api().post('/v1/groups').set(aarav.auth).send({
      id, myMemberId: m.me, name: 'Trip', members: [{ id: m.priya, name: 'Priya' }], expenses: [outsider],
    });
    expect(res2.status).toBe(400);
    expect(await prisma.group.count({ where: { id } })).toBe(0);

    // The group alone still goes in, as before.
    await api().post('/v1/groups').set(aarav.auth).send({ id, myMemberId: m.me, name: 'Trip', members: [{ id: m.priya, name: 'Priya' }] }).expect(201);
  });

  it('refuses an id that is already used elsewhere', async () => {
    const aarav = await signIn();
    const m = people();
    const first = expense('Cab', 30_000, m.me, { [m.priya]: 30_000 });
    await api().post('/v1/groups').set(aarav.auth).send({
      id: uuid(), myMemberId: m.me, name: 'One', members: [{ id: m.priya, name: 'Priya' }], expenses: [first],
    }).expect(201);
    const m2 = people();
    const reused = { ...expense('Cab', 30_000, m2.me, { [m2.priya]: 30_000 }), id: first.id };
    const res = await api().post('/v1/groups').set(aarav.auth).send({
      id: uuid(), myMemberId: m2.me, name: 'Two', members: [{ id: m2.priya, name: 'Priya' }], expenses: [reused],
    });
    expect(res.status).toBe(409);
  });
});
