import { beforeAll, describe, expect, it } from 'vitest';
import { prisma } from '../src/lib/db.js';
import { api, signIn, uuid } from './helpers.js';
import { inviteCode } from '../src/routes/groups.js';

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
    bad.splits[0]!.amount -= 100; // a rupee: a paisa is refused on its own (GE11)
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
    expect(inv.body.link).toBe(`veyamoney://invite/${inv.body.code}`);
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

/** Kabir's flat: Rohan, a guest and the kitty have no app; Sam and Tara joined with the app. */
async function flat() {
  const owner = await signIn(undefined, 'Kabir');
  const sam = await signIn(undefined, 'Sam');
  const tara = await signIn(undefined, 'Tara');
  const g = uuid();
  const m = { owner: uuid(), rohan: uuid(), guest: uuid(), kitty: uuid(), sam: '', tara: '' };
  await api().post('/v1/groups').set(owner.auth).send({
    id: g, myMemberId: m.owner, name: 'Flat', hasKitty: true,
    members: [
      { id: m.rohan, name: 'Rohan', upi: 'rohan@okaxis', phone: '+919800000001' },
      { id: m.guest, name: 'Zoya', role: 'guest' },
      { id: m.kitty, name: 'Kitty', role: 'kitty' },
    ],
  }).expect(201);
  const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
  m.sam = (await api().post(`/v1/invites/${inv.body.code}/accept`).set(sam.auth).send({}).expect(201)).body.memberId;
  m.tara = (await api().post(`/v1/invites/${inv.body.code}/accept`).set(tara.auth).send({}).expect(201)).body.memberId;
  return { owner, sam, tara, g, m };
}

describe('receipts on expenses', () => {
  it('takes only receipts you uploaded, or the one already on the expense', async () => {
    const { owner, sam, g, m } = await flat();
    const mine = (s: Session) => `receipts/${s.userId}/${uuid()}.jpg`;
    const flows = { amount: 60_000, spentOn: today, payers: [{ memberId: m.owner, amount: 60_000 }], splits: [{ memberId: m.owner, amount: 30_000 }, { memberId: m.sam, amount: 30_000 }] };
    const ownerKey = mine(owner);

    const stolen = await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({ id: uuid(), title: 'Gas', ...flows, receiptKey: mine(sam) });
    expect(stolen.status).toBe(400);
    expect(stolen.body.error.message).toContain("wasn't uploaded by you");
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({ id: uuid(), title: 'Gas', ...flows, receiptKey: 'receipts/other/x.jpg' }).expect(400);

    const id = uuid();
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({ id, title: 'Gas', ...flows, receiptKey: ownerKey }).expect(201);
    // Sam edits Kabir's expense: keeping Kabir's receipt is fine, swapping in someone else's isn't.
    const kept = await api().patch(`/v1/groups/${g}/expenses/${id}`).set(sam.auth).send({ title: 'Gas bill', ...flows, receiptKey: ownerKey }).expect(200);
    expect(kept.body.expense.receiptKey).toBe(ownerKey);
    await api().patch(`/v1/groups/${g}/expenses/${id}`).set(sam.auth).send({ title: 'Gas bill', ...flows, receiptKey: mine(owner) }).expect(400);
    const samKey = mine(sam);
    const swapped = await api().patch(`/v1/groups/${g}/expenses/${id}`).set(sam.auth).send({ title: 'Gas bill', ...flows, receiptKey: samKey }).expect(200);
    expect(swapped.body.expense.receiptKey).toBe(samKey);
    const cleared = await api().patch(`/v1/groups/${g}/expenses/${id}`).set(sam.auth).send({ title: 'Gas bill', ...flows, receiptKey: null }).expect(200);
    expect(cleared.body.expense.receiptKey).toBeNull();
  });
});

describe('editing members', () => {
  it("only the owner changes someone else's UPI ID or phone; anyone can rename people without the app", async () => {
    const { owner, sam, g, m } = await flat();
    const renamed = await api().patch(`/v1/groups/${g}/members/${m.rohan}`).set(sam.auth).send({ name: 'Rohan K', extra: { initials: 'RK' } }).expect(200);
    expect(renamed.body.member).toMatchObject({ name: 'Rohan K', upi: 'rohan@okaxis', extra: { initials: 'RK' } });
    // The app sends the whole row: unchanged UPI and phone are fine.
    await api().patch(`/v1/groups/${g}/members/${m.rohan}`).set(sam.auth).send({ name: 'Rohan', upi: 'rohan@okaxis', phone: '+919800000001' }).expect(200);

    const upi = await api().patch(`/v1/groups/${g}/members/${m.rohan}`).set(sam.auth).send({ upi: 'sam@okaxis' });
    expect(upi.status).toBe(403);
    expect(upi.body.error.message).toBe("Only the group's owner can change someone's UPI ID or phone number");
    await api().patch(`/v1/groups/${g}/members/${m.rohan}`).set(sam.auth).send({ phone: '+919811111111' }).expect(403);
    await api().patch(`/v1/groups/${g}/members/${m.rohan}`).set(sam.auth).send({ upi: null }).expect(403);
    await api().patch(`/v1/groups/${g}/members/${m.guest}`).set(sam.auth).send({ upi: 'zoya@ybl' }).expect(403);

    const byOwner = await api().patch(`/v1/groups/${g}/members/${m.rohan}`).set(owner.auth).send({ upi: 'rohan@ybl', phone: '+919822222222' }).expect(200);
    expect(byOwner.body.member).toMatchObject({ upi: 'rohan@ybl', phone: '+919822222222' });
    // Your own row is yours to change; other people with the app edit their own.
    await api().patch(`/v1/groups/${g}/members/${m.sam}`).set(sam.auth).send({ upi: 'sam@okaxis' }).expect(200);
    await api().patch(`/v1/groups/${g}/members/${m.sam}`).set(owner.auth).send({ name: 'Samuel' }).expect(403);
  });
});

describe('removing members', () => {
  it('anyone removes people without the app; only the owner removes people with it', async () => {
    const { owner, sam, tara, g, m } = await flat();
    await api().delete(`/v1/groups/${g}/members/${m.guest}`).set(sam.auth).expect(200);
    await api().delete(`/v1/groups/${g}/members/${m.kitty}`).set(sam.auth).expect(200);

    const app = await api().delete(`/v1/groups/${g}/members/${m.tara}`).set(sam.auth);
    expect(app.status).toBe(403);
    expect(app.body.error.message).toBe("Only the group's owner can remove someone who has the app");
    await api().delete(`/v1/groups/${g}/members/${m.owner}`).set(sam.auth).expect(403);
    // The owner leaves through /leave, not by removing themselves.
    await api().delete(`/v1/groups/${g}/members/${m.owner}`).set(owner.auth).expect(400);

    // Balances still have to be settled first.
    const e = uuid();
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({
      id: e, title: 'Milk', amount: 10_000, spentOn: today,
      payers: [{ memberId: m.owner, amount: 10_000 }], splits: [{ memberId: m.rohan, amount: 10_000 }],
    }).expect(201);
    await api().delete(`/v1/groups/${g}/members/${m.rohan}`).set(sam.auth).expect(409);
    await api().delete(`/v1/groups/${g}/expenses/${e}`).set(owner.auth).expect(200);
    await api().delete(`/v1/groups/${g}/members/${m.rohan}`).set(sam.auth).expect(200);

    await api().delete(`/v1/groups/${g}/members/${m.tara}`).set(owner.auth).expect(200);
    await api().get(`/v1/groups/${g}`).set(tara.auth).expect(403);
    await api().post(`/v1/groups/${g}/leave`).set(sam.auth).expect(200);
    const left = await api().get(`/v1/groups/${g}`).set(owner.auth).expect(200);
    expect(left.body.members.filter((x: { leftAt: string | null }) => !x.leftAt).map((x: { id: string }) => x.id)).toEqual([m.owner]);
  });
});

describe('people you know', () => {
  it('adds someone you have shared a group with straight away, and nobody else', async () => {
    const asha = await signIn(undefined, 'Asha');
    const bilal = await signIn(undefined, 'Bilal');
    const stranger = await signIn(undefined, 'Stranger');
    await api().patch('/v1/me').set(bilal.auth).send({ upi: 'bilal@okaxis' }).expect(200);
    expect((await api().get('/v1/people').set(asha.auth).expect(200)).body.people).toEqual([]);

    // The first time, by the link.
    const first = uuid();
    await api().post('/v1/groups').set(asha.auth).send({ id: first, myMemberId: uuid(), name: 'Flat 302' }).expect(201);
    const { code } = (await api().post(`/v1/groups/${first}/invites`).set(asha.auth).expect(201)).body as { code: string };
    await api().post(`/v1/invites/${code}/accept`).set(bilal.auth).send({}).expect(201);
    expect((await api().get('/v1/people').set(asha.auth).expect(200)).body.people).toEqual([{ userId: bilal.userId, name: 'Bilal' }]);
    expect((await api().get('/v1/people').set(bilal.auth).expect(200)).body.people).toEqual([{ userId: asha.userId, name: 'Asha' }]);

    // After that, straight in: as their own account, with their own details.
    const second = uuid();
    const row = uuid();
    const made = await api().post('/v1/groups').set(asha.auth)
      .send({ id: second, myMemberId: uuid(), name: 'Goa', members: [{ id: row, name: 'Billu', upi: 'wrong@upi', userId: bilal.userId }] }).expect(201);
    expect(made.body.members.find((m: { id: string }) => m.id === row)).toMatchObject({ userId: bilal.userId, name: 'Bilal', upi: 'bilal@okaxis', hasApp: true });
    await api().get(`/v1/groups/${second}`).set(bilal.auth).expect(200);

    // Someone you've never shared a group with has to open the link themselves.
    await api().post(`/v1/groups/${second}/members`).set(asha.auth).send({ id: uuid(), name: 'S', userId: stranger.userId }).expect(403);
    await api().post('/v1/groups').set(asha.auth)
      .send({ id: uuid(), myMemberId: uuid(), name: 'No', members: [{ id: uuid(), name: 'S', userId: stranger.userId }] }).expect(403);
    // Already in: the row they have, not a second one.
    const again = await api().post(`/v1/groups/${second}/members`).set(asha.auth).send({ id: uuid(), name: 'Bilal', userId: bilal.userId }).expect(200);
    expect(again.body.member.id).toBe(row);
  });

  it('remembers people after the group is gone', async () => {
    const asha = await signIn(undefined, 'Asha');
    const bilal = await signIn(undefined, 'Bilal');
    const g = uuid();
    await api().post('/v1/groups').set(asha.auth).send({ id: g, myMemberId: uuid(), name: 'Trip' }).expect(201);
    const { code } = (await api().post(`/v1/groups/${g}/invites`).set(asha.auth).expect(201)).body as { code: string };
    await api().post(`/v1/invites/${code}/accept`).set(bilal.auth).send({}).expect(201);
    await api().delete(`/v1/groups/${g}`).set(asha.auth).expect(200);
    expect((await api().get('/v1/people').set(asha.auth).expect(200)).body.people).toEqual([{ userId: bilal.userId, name: 'Bilal' }]);
  });
});

describe('restoring and history (R5, R6)', () => {
  it('brings back a deleted expense within 30 days, balances and all, and shows who did what', async () => {
    const { owner, sam, g, m } = await flat();
    const e = uuid();
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({
      id: e, title: 'Wi-Fi', amount: 120_000, spentOn: today,
      payers: [{ memberId: m.owner, amount: 120_000 }], splits: [{ memberId: m.owner, amount: 60_000 }, { memberId: m.sam, amount: 60_000 }],
    }).expect(201);
    await api().delete(`/v1/groups/${g}/expenses/${e}`).set(sam.auth).expect(200);
    const gone = await api().get(`/v1/groups/${g}/balances`).set(owner.auth).expect(200);
    expect(gone.body.total).toBe(0);

    const list = await api().get(`/v1/groups/${g}/deleted`).set(sam.auth).expect(200);
    expect(list.body.expenses.map((x: { id: string; title: string }) => `${x.id}:${x.title}`)).toEqual([`${e}:Wi-Fi`]);
    const back = await api().post(`/v1/groups/${g}/expenses/${e}/restore`).set(sam.auth).expect(200);
    expect(back.body.expense.deleted).toBe(false);
    expect((await api().get(`/v1/groups/${g}/balances`).set(owner.auth).expect(200)).body.total).toBe(120_000);
    expect((await api().get(`/v1/groups/${g}/deleted`).set(sam.auth).expect(200)).body.expenses).toEqual([]);
    // Twice is harmless.
    await api().post(`/v1/groups/${g}/expenses/${e}/restore`).set(sam.auth).expect(200);

    // One expense's history, newest first, with who did it.
    const history = await api().get(`/v1/groups/${g}/activity?expenseId=${e}`).set(owner.auth).expect(200);
    expect(history.body.events.map((x: { kind: string; actorName: string }) => `${x.kind}:${x.actorName}`))
      .toEqual(['expense.restored:Sam', 'expense.deleted:Sam', 'expense.added:Kabir']);
    expect(history.body.events[0].actorMemberId).toBe(m.sam);

    // Older than 30 days: gone for good.
    const old = uuid();
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send({
      id: old, title: 'Old', amount: 10_000, spentOn: today,
      payers: [{ memberId: m.owner, amount: 10_000 }], splits: [{ memberId: m.owner, amount: 10_000 }],
    }).expect(201);
    await api().delete(`/v1/groups/${g}/expenses/${old}`).set(owner.auth).expect(200);
    await prisma.expense.update({ where: { id: old }, data: { updatedAt: new Date(Date.now() - 31 * 24 * 3600_000) } });
    await api().post(`/v1/groups/${g}/expenses/${old}/restore`).set(owner.auth).expect(404);
  });

  it('lets the owner bring back a deleted group for 30 days', async () => {
    const { owner, sam, g } = await flat();
    await api().delete(`/v1/groups/${g}`).set(owner.auth).expect(200);
    await api().get(`/v1/groups/${g}`).set(sam.auth).expect(404);
    const mine = await api().get('/v1/groups/deleted').set(owner.auth).expect(200);
    expect(mine.body.groups.map((x: { id: string }) => x.id)).toContain(g);
    expect((await api().get('/v1/groups/deleted').set(sam.auth).expect(200)).body.groups).toEqual([]);
    await api().post(`/v1/groups/${g}/restore`).set(sam.auth).expect(403);
    const back = await api().post(`/v1/groups/${g}/restore`).set(owner.auth).expect(200);
    expect(back.body.group.name).toBe('Flat');
    await api().get(`/v1/groups/${g}`).set(sam.auth).expect(200);
    const listed = await api().get('/v1/groups').set(sam.auth).expect(200);
    expect(listed.body.groups.map((x: { id: string }) => x.id)).toContain(g);
  });

  it('lets the owner empty Recently deleted for good, and nobody else', async () => {
    const { owner, sam, g } = await flat();
    await api().delete(`/v1/groups/${g}`).set(owner.auth).expect(200);
    // Someone else emptying theirs touches nothing of yours.
    expect((await api().delete('/v1/groups/deleted').set(sam.auth).expect(200)).body.removed).toBe(0);
    expect((await api().get('/v1/groups/deleted').set(owner.auth).expect(200)).body.groups.map((x: { id: string }) => x.id)).toContain(g);
    expect((await api().delete('/v1/groups/deleted').set(owner.auth).expect(200)).body.removed).toBe(1);
    expect((await api().get('/v1/groups/deleted').set(owner.auth).expect(200)).body.groups).toEqual([]);
    await api().post(`/v1/groups/${g}/restore`).set(owner.auth).expect(404);
  });
});

describe('invite codes', () => {
  it('are 8 characters from the unambiguous alphabet', () => {
    const codes = Array.from({ length: 500 }, inviteCode);
    for (const c of codes) expect(c).toMatch(/^[A-HJ-NP-Z2-9]{8}$/);
    expect(new Set(codes).size).toBe(codes.length);
  });
});

describe('settle-ups confirmed by the bank (edge case R19)', () => {
  it('a settle-up can be marked confirmed by bank; who paid and how much stay as they were', async () => {
    const asha = await signIn(undefined, 'Asha');
    const g = uuid();
    const m = { asha: uuid(), bilal: uuid() };
    await api().post('/v1/groups').set(asha.auth).send({ id: g, myMemberId: m.asha, name: 'Flat', members: [{ id: m.bilal, name: 'Bilal' }] }).expect(201);
    const s = uuid();
    await api().post(`/v1/groups/${g}/settlements`).set(asha.auth).send({
      id: s, fromMember: m.asha, toMember: m.bilal, amount: 50_000, method: 'UPI', extra: { kind: 'settle', day: 3, monthsAgo: 0 },
    }).expect(201);
    const before = await api().get(`/v1/groups/${g}/changes?since=0`).set(asha.auth).expect(200);

    await api().patch(`/v1/groups/${g}/settlements/${s}`).set(asha.auth).send({ extra: { bankConfirmed: true }, amount: 1 }).expect(200);
    const after = await api().get(`/v1/groups/${g}/changes?since=${before.body.cursor}`).set(asha.auth).expect(200);
    expect(after.body.settlements).toHaveLength(1);
    expect(after.body.settlements[0]).toMatchObject({ amount: 50_000, extra: { kind: 'settle', day: 3, monthsAgo: 0, bankConfirmed: true } });

    const outsider = await signIn();
    await api().patch(`/v1/groups/${g}/settlements/${s}`).set(outsider.auth).send({ extra: {} }).expect(403);
    await api().patch(`/v1/groups/${g}/settlements/${uuid()}`).set(asha.auth).send({ extra: {} }).expect(404);
  });
});

describe('people who are not on the app yet', () => {
  const setUp = async () => {
    const owner = await signIn(undefined, 'Bhavna');
    const g = uuid();
    const m = { owner: uuid(), arnav: uuid(), rahul: uuid() };
    await api().post('/v1/groups').set(owner.auth).send({
      id: g, myMemberId: m.owner, name: 'Goa trip', members: [{ id: m.arnav, name: 'Arnavv' }, { id: m.rahul, name: 'Rahul' }],
    }).expect(201);
    return { owner, g, m };
  };

  it('a personal invite is for one person, works once, and takes their own name', async () => {
    const { owner, g, m } = await setUp();
    const first = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).send({ memberId: m.arnav }).expect(201);
    expect(first.body.memberId).toBe(m.arnav);
    // Asking again ends the link before.
    const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).send({ memberId: m.arnav }).expect(201);
    const arnav = await signIn(undefined, 'Arnav');
    await api().get(`/v1/invites/${first.body.code}`).set(arnav.auth).expect(404);

    const preview = await api().get(`/v1/invites/${inv.body.code}`).set(arnav.auth).expect(200);
    expect(preview.body.for).toEqual({ id: m.arnav, name: 'Arnavv' });
    expect(preview.body.invitedBy).toBe('Bhavna');

    // Whatever is asked for, a personal invite joins as the person it was made for.
    const join = await api().post(`/v1/invites/${inv.body.code}/accept`).set(arnav.auth).send({ memberId: m.rahul }).expect(201);
    expect(join.body).toMatchObject({ groupId: g, memberId: m.arnav, joined: true });
    const detail = await api().get(`/v1/groups/${g}`).set(owner.auth).expect(200);
    expect(detail.body.members.find((x: { id: string }) => x.id === m.arnav)).toMatchObject({ name: 'Arnav', hasApp: true });
    expect(detail.body.members.find((x: { id: string }) => x.id === m.rahul)).toMatchObject({ name: 'Rahul', hasApp: false });

    // Spent: nobody else can use it, and no new one can be made for someone who has joined.
    const stranger = await signIn(undefined, 'Stranger');
    await api().get(`/v1/invites/${inv.body.code}`).set(stranger.auth).expect(404);
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(stranger.auth).expect(404);
    await api().post(`/v1/groups/${g}/invites`).set(owner.auth).send({ memberId: m.arnav }).expect(409);
    await api().post(`/v1/groups/${g}/invites`).set(owner.auth).send({ memberId: uuid() }).expect(404);
  });

  it('resetting the group link ends the old one and leaves personal links alone', async () => {
    const { owner, g, m } = await setUp();
    const old = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    expect(old.body.memberId).toBeNull();
    const personal = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).send({ memberId: m.rahul }).expect(201);
    const fresh = await api().post(`/v1/groups/${g}/invites/reset`).set(owner.auth).expect(201);
    expect(fresh.body.code).not.toBe(old.body.code);

    const joiner = await signIn(undefined, 'Joiner');
    await api().get(`/v1/invites/${old.body.code}`).set(joiner.auth).expect(404);
    const open = await api().get(`/v1/invites/${fresh.body.code}`).set(joiner.auth).expect(200);
    expect(open.body.for).toBeNull();
    await api().get(`/v1/invites/${personal.body.code}`).set(joiner.auth).expect(200);
    const outsider = await signIn();
    await api().post(`/v1/groups/${g}/invites/reset`).set(outsider.auth).expect(403);
  });

  it('the owner can undo a join that went to the wrong person', async () => {
    const { owner, g, m } = await setUp();
    const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    const wrong = await signIn(undefined, 'Wrong person');
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(wrong.auth).send({ memberId: m.rahul }).expect(201);
    await api().get(`/v1/groups/${g}`).set(wrong.auth).expect(200);

    // Not for anyone but the owner, and not on the owner.
    await api().post(`/v1/groups/${g}/members/${m.arnav}/unclaim`).set(wrong.auth).expect(403);
    await api().post(`/v1/groups/${g}/members/${m.owner}/unclaim`).set(owner.auth).expect(400);

    const undone = await api().post(`/v1/groups/${g}/members/${m.rahul}/unclaim`).set(owner.auth).expect(200);
    expect(undone.body).toMatchObject({ changed: true, member: { id: m.rahul, hasApp: false } });
    await api().get(`/v1/groups/${g}`).set(wrong.auth).expect(403);
    // The place is free again, for the right person.
    const right = await signIn(undefined, 'Rahul M');
    const again = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).send({ memberId: m.rahul }).expect(201);
    await api().post(`/v1/invites/${again.body.code}/accept`).set(right.auth).expect(201);
  });

  it('joining one group joins nothing else, and a guest can become a member', async () => {
    const { owner, g, m } = await setUp();
    const arnav = await signIn(undefined, 'Arnav');

    // A second group where the same person was added by name, with a one-off guest.
    const flat = uuid();
    const f = { owner: uuid(), arnav: uuid(), guest: uuid() };
    await api().post('/v1/groups').set(owner.auth).send({
      id: flat, myMemberId: f.owner, name: 'Flat', members: [{ id: f.arnav, name: 'Arnavv' }, { id: f.guest, name: 'Dad', role: 'guest' }],
    }).expect(201);

    // Each place has its own link, tied to its own group.
    const first = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).send({ memberId: m.arnav }).expect(201);
    const second = await api().post(`/v1/groups/${flat}/invites`).set(owner.auth).send({ memberId: f.arnav }).expect(201);
    expect(second.body.code).not.toBe(first.body.code);
    await api().post(`/v1/groups/${flat}/invites`).set(owner.auth).send({ memberId: m.arnav }).expect(404);

    await api().post(`/v1/invites/${first.body.code}/accept`).set(arnav.auth).expect(201);
    // In the one group, and still only a name in the other.
    await api().get(`/v1/groups/${flat}`).set(arnav.auth).expect(403);
    const before = await api().get(`/v1/groups/${flat}`).set(owner.auth).expect(200);
    expect(before.body.members.find((x: { id: string }) => x.id === f.arnav)).toMatchObject({ name: 'Arnavv', hasApp: false });

    // Nobody can put their account on that place for them, not even the owner who knows them now.
    const me = await api().get('/v1/me').set(arnav.auth).expect(200);
    const account = me.body.user?.id ?? me.body.id;
    const put = await api().patch(`/v1/groups/${flat}/members/${f.arnav}`).set(owner.auth).send({ name: 'Arnavv', userId: account }).expect(200);
    expect(put.body.member).toMatchObject({ name: 'Arnavv', hasApp: false });
    await api().get(`/v1/groups/${flat}`).set(arnav.auth).expect(403);

    // The other group's own link is what joins it.
    const preview = await api().get(`/v1/invites/${second.body.code}`).set(arnav.auth).expect(200);
    expect(preview.body.for).toMatchObject({ id: f.arnav });
    await api().post(`/v1/invites/${second.body.code}/accept`).set(arnav.auth).expect(201);
    await api().get(`/v1/groups/${flat}`).set(arnav.auth).expect(200);

    const promoted = await api().patch(`/v1/groups/${flat}/members/${f.guest}`).set(owner.auth).send({ role: 'member' }).expect(200);
    expect(promoted.body.member.role).toBe('member');
    // A role is only ever raised from guest: the owner stays the owner.
    const still = await api().patch(`/v1/groups/${flat}/members/${f.owner}`).set(owner.auth).send({ role: 'member' }).expect(200);
    expect(still.body.member.role).toBe('owner');
  });
});
