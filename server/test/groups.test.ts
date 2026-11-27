import { beforeAll, describe, expect, it } from 'vitest';
import { api, signIn, uuid } from './helpers.js';

type Session = Awaited<ReturnType<typeof signIn>>;
const today = '2026-11-12';

describe('groups', () => {
  let aarav: Session;
  let priyaUser: Session;
  const g = uuid();
  const m = { aarav: uuid(), priya: uuid(), rohan: uuid() };

  const expense = (id: string, amount: number, payer: string, split: string[], extra: object = {}) => {
    const share = Math.floor(amount / split.length);
    const splits = split.map((memberId, i) => ({ memberId, amount: i === 0 ? amount - share * (split.length - 1) : share }));
    return { id, title: 'Dinner', amount, spentOn: today, payers: [{ memberId: payer, amount }], splits, ...extra };
  };

  beforeAll(async () => {
    aarav = await signIn(undefined, 'Aarav');
    priyaUser = await signIn(undefined, 'Priya S');
    const res = await api().post('/v1/groups').set(aarav.auth).send({
      id: g, myMemberId: m.aarav, name: 'Goa trip', tripMode: true,
      members: [{ id: m.priya, name: 'Priya' }, { id: m.rohan, name: 'Rohan' }],
    }).expect(201);
    expect(res.body.members).toHaveLength(3);
    expect(res.body.myMemberId).toBe(m.aarav);
  });

  it('creating the same group twice is harmless', async () => {
    const again = await api().post('/v1/groups').set(aarav.auth).send({ id: g, myMemberId: m.aarav, name: 'Goa trip' }).expect(200);
    expect(again.body.members).toHaveLength(3);
  });

  it('keeps people out of groups they are not in', async () => {
    await api().get(`/v1/groups/${g}`).set(priyaUser.auth).expect(403);
    await api().get(`/v1/groups/${uuid()}`).set(aarav.auth).expect(404);
  });

  it('adds expenses and works out balances and simplified debts', async () => {
    await api().post(`/v1/groups/${g}/expenses`).set(aarav.auth).send(expense(uuid(), 1_800_000, m.aarav, [m.aarav, m.priya, m.rohan])).expect(201);
    await api().post(`/v1/groups/${g}/expenses`).set(aarav.auth).send(expense(uuid(), 450_000, m.priya, [m.aarav, m.priya, m.rohan])).expect(201);
    const b = await api().get(`/v1/groups/${g}/balances`).set(aarav.auth).expect(200);
    const net = Object.fromEntries(b.body.members.map((x: { memberId: string; net: number }) => [x.memberId, x.net]));
    expect(net).toEqual({ [m.aarav]: 1_050_000, [m.priya]: -300_000, [m.rohan]: -750_000 });
    expect(b.body.debts).toEqual([
      { from: m.rohan, to: m.aarav, amount: 750_000 },
      { from: m.priya, to: m.aarav, amount: 300_000 },
    ]);
    expect(b.body.total).toBe(2_250_000);
  });

  it('refuses splits that do not add up, or include outsiders', async () => {
    const bad = expense(uuid(), 100_000, m.aarav, [m.aarav, m.priya]);
    bad.splits[0]!.amount -= 1;
    const res = await api().post(`/v1/groups/${g}/expenses`).set(aarav.auth).send(bad);
    expect(res.status).toBe(400);
    expect(res.body.error.message).toContain('split adds up');
    await api().post(`/v1/groups/${g}/expenses`).set(aarav.auth).send(expense(uuid(), 100_000, m.aarav, [m.aarav, uuid()])).expect(400);
  });

  it('the same expense id twice creates it once', async () => {
    const id = uuid();
    const body = expense(id, 30_000, m.aarav, [m.aarav, m.rohan], { title: 'Chai' });
    await api().post(`/v1/groups/${g}/expenses`).set(aarav.auth).send(body).expect(201);
    await api().post(`/v1/groups/${g}/expenses`).set(aarav.auth).send(body).expect(200);
    const list = await api().get(`/v1/groups/${g}/expenses`).set(aarav.auth).expect(200);
    expect(list.body.expenses.filter((e: { id: string }) => e.id === id)).toHaveLength(1);
    await api().delete(`/v1/groups/${g}/expenses/${id}`).set(aarav.auth).expect(200);
  });

  it('edits with a version check, and deletes softly', async () => {
    const id = uuid();
    await api().post(`/v1/groups/${g}/expenses`).set(aarav.auth).send(expense(id, 60_000, m.aarav, [m.aarav, m.priya])).expect(201);
    const edited = await api().patch(`/v1/groups/${g}/expenses/${id}`).set(aarav.auth)
      .send({ ...expense(id, 80_000, m.aarav, [m.aarav, m.priya]), baseVersion: 1 }).expect(200);
    expect(edited.body.expense).toMatchObject({ amount: 80_000, version: 2 });
    const stale = await api().patch(`/v1/groups/${g}/expenses/${id}`).set(aarav.auth)
      .send({ ...expense(id, 90_000, m.aarav, [m.aarav, m.priya]), baseVersion: 1 });
    expect(stale.status).toBe(409);
    expect(stale.body.error.details.server.amount).toBe(80_000);
    await api().delete(`/v1/groups/${g}/expenses/${id}`).set(aarav.auth).expect(200);
    const b = await api().get(`/v1/groups/${g}/balances`).set(aarav.auth);
    expect(b.body.total).toBe(2_250_000);
  });

  it('a change feed returns only what changed after the cursor', async () => {
    const all = await api().get(`/v1/groups/${g}/changes?since=0`).set(aarav.auth).expect(200);
    expect(all.body.group.name).toBe('Goa trip');
    expect(all.body.members).toHaveLength(3);
    const cursor = all.body.cursor;
    const none = await api().get(`/v1/groups/${g}/changes?since=${cursor}`).set(aarav.auth).expect(200);
    expect(none.body).toMatchObject({ group: null, members: [], expenses: [], settlements: [], cursor });
    await api().patch(`/v1/groups/${g}`).set(aarav.auth).send({ name: 'Goa trip 2026' }).expect(200);
    const one = await api().get(`/v1/groups/${g}/changes?since=${cursor}`).set(aarav.auth).expect(200);
    expect(one.body.group.name).toBe('Goa trip 2026');
    expect(one.body.cursor).toBeGreaterThan(cursor);
  });

  it('invites someone who claims an existing member and sees the group', async () => {
    const inv = await api().post(`/v1/groups/${g}/invites`).set(aarav.auth).expect(201);
    expect(inv.body.link).toBe(`finance://invite/${inv.body.code}`);
    const preview = await api().get(`/v1/invites/${inv.body.code.toLowerCase()}`).set(priyaUser.auth).expect(200);
    expect(preview.body.members.find((x: { id: string }) => x.id === m.priya)).toMatchObject({ claimed: false });

    const join = await api().post(`/v1/invites/${inv.body.code}/accept`).set(priyaUser.auth).send({ memberId: m.priya }).expect(201);
    expect(join.body).toMatchObject({ groupId: g, memberId: m.priya, joined: true });
    // Nobody else can claim Priya now.
    const other = await signIn();
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(other.auth).send({ memberId: m.priya }).expect(409);

    const mine = await api().get('/v1/groups').set(priyaUser.auth).expect(200);
    expect(mine.body.groups[0]).toMatchObject({ id: g, myMemberId: m.priya, myNet: -300_000 });
    await api().get('/v1/invites/NOPE2345').set(priyaUser.auth).expect(404);
  });

  it('records settlements, and you can only leave once settled', async () => {
    const leave = await api().post(`/v1/groups/${g}/leave`).set(priyaUser.auth);
    expect(leave.status).toBe(409);
    expect(leave.body.error.message).toContain('Settle up first');

    await api().post(`/v1/groups/${g}/settlements`).set(priyaUser.auth)
      .send({ id: uuid(), fromMember: m.priya, toMember: m.aarav, amount: 300_000, method: 'UPI' }).expect(201);
    const b = await api().get(`/v1/groups/${g}/balances`).set(aarav.auth);
    expect(b.body.members.find((x: { memberId: string }) => x.memberId === m.priya).net).toBe(0);
    expect(b.body.debts).toEqual([{ from: m.rohan, to: m.aarav, amount: 750_000 }]);

    const activity = await api().get(`/v1/groups/${g}/activity`).set(aarav.auth).expect(200);
    expect(activity.body.events[0].kind).toBe('settlement.added');

    await api().post(`/v1/groups/${g}/leave`).set(priyaUser.auth).expect(200);
    await api().get(`/v1/groups/${g}`).set(priyaUser.auth).expect(403);
  });

  it('only the owner deletes the group', async () => {
    const bob = await signIn();
    const gid = uuid();
    const mid = uuid();
    await api().post('/v1/groups').set(bob.auth).send({ id: gid, myMemberId: mid, name: 'Flat' }).expect(201);
    const inv = await api().post(`/v1/groups/${gid}/invites`).set(bob.auth).expect(201);
    const sam = await signIn();
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(sam.auth).send({}).expect(201);
    await api().delete(`/v1/groups/${gid}`).set(sam.auth).expect(403);
    await api().delete(`/v1/groups/${gid}`).set(bob.auth).expect(200);
    await api().get(`/v1/groups/${gid}`).set(bob.auth).expect(404);
  });
});

describe('account', () => {
  it('deleting an account keeps group history but drops the name', async () => {
    const owner = await signIn(undefined, 'Kabir');
    const leaver = await signIn(undefined, 'Zoya');
    const gid = uuid();
    await api().post('/v1/groups').set(owner.auth).send({ id: gid, myMemberId: uuid(), name: 'Office lunch' }).expect(201);
    const inv = await api().post(`/v1/groups/${gid}/invites`).set(owner.auth).expect(201);
    const { body } = await api().post(`/v1/invites/${inv.body.code}/accept`).set(leaver.auth).send({}).expect(201);

    await api().delete('/v1/me').set(leaver.auth).expect(200);
    await api().get('/v1/me').set(leaver.auth).expect(401);
    const detail = await api().get(`/v1/groups/${gid}`).set(owner.auth).expect(200);
    const gone = detail.body.members.find((x: { id: string }) => x.id === body.memberId);
    expect(gone).toMatchObject({ name: 'Deleted user', userId: null, hasApp: false });
  });
});

describe('app-owned group details', () => {
  it('keeps extra fields, guests and the kitty, and any payment method name', async () => {
    const a = await signIn(undefined, 'Aarav');
    const g = uuid();
    const m = { me: uuid(), rahul: uuid(), guest: uuid(), kitty: uuid() };
    await api().post('/v1/groups').set(a.auth).send({
      id: g, myMemberId: m.me, name: 'Flat', hasKitty: true,
      extra: { meta: 'Rent, Wi-Fi', memberOrder: ['me', 'rahul'] }, myExtra: { personId: 'me' },
      members: [
        { id: m.rahul, name: 'Rahul', extra: { personId: 'rahul', initials: 'RS' } },
        { id: m.guest, name: 'Zoya', role: 'guest' },
        { id: m.kitty, name: 'Kitty', role: 'kitty' },
      ],
    }).expect(201);
    await api().post(`/v1/groups/${g}/members`).set(a.auth).send({ id: uuid(), name: 'Boss', role: 'owner' }).expect(400);

    const e = uuid();
    await api().post(`/v1/groups/${g}/expenses`).set(a.auth).send({
      id: e, title: 'Groceries', amount: 90_000, spentOn: '2026-11-10', method: 'GPay',
      extra: { paidBy: 'me', discount: 5_000 },
      payers: [{ memberId: m.me, amount: 90_000 }],
      splits: [{ memberId: m.me, amount: 30_000 }, { memberId: m.rahul, amount: 30_000 }, { memberId: m.guest, amount: 30_000 }],
    }).expect(201);
    await api().post(`/v1/groups/${g}/settlements`).set(a.auth).send({
      id: uuid(), fromMember: m.rahul, toMember: m.kitty, amount: 20_000, method: 'PhonePe', extra: { kind: 'kitty', day: 11, monthsAgo: 0 },
    }).expect(201);
    await api().patch(`/v1/groups/${g}`).set(a.auth).send({ extra: { meta: 'Rent only', memberOrder: ['rahul', 'me'] } }).expect(200);
    await api().post(`/v1/groups/${g}/expenses`).set(a.auth).send({
      id: uuid(), title: 'Too much', amount: 100, spentOn: '2026-11-10', extra: { blob: 'x'.repeat(30_000) },
      payers: [{ memberId: m.me, amount: 100 }], splits: [{ memberId: m.me, amount: 100 }],
    }).expect(400);

    const c = await api().get(`/v1/groups/${g}/changes?since=0`).set(a.auth).expect(200);
    expect(c.body.group.extra).toEqual({ meta: 'Rent only', memberOrder: ['rahul', 'me'] });
    const roles = Object.fromEntries(c.body.members.map((x: { id: string; role: string }) => [x.id, x.role]));
    expect(roles).toEqual({ [m.me]: 'owner', [m.rahul]: 'member', [m.guest]: 'guest', [m.kitty]: 'kitty' });
    expect(c.body.members.find((x: { id: string }) => x.id === m.rahul).extra).toEqual({ personId: 'rahul', initials: 'RS' });
    expect(c.body.expenses[0]).toMatchObject({ method: 'GPay', extra: { paidBy: 'me', discount: 5_000 } });
    expect(c.body.settlements[0]).toMatchObject({ method: 'PhonePe', extra: { kind: 'kitty', day: 11, monthsAgo: 0 } });
  });
});
