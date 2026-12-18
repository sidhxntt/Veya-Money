import { describe, expect, it } from 'vitest';
import { prisma } from '../src/lib/db.js';
import { sameNameHint } from '../src/routes/groups.js';
import { api, signIn, uuid } from './helpers.js';

/** Group membership, invites and large groups, from "Veya Money: deeper edge cases"; the ids in each name are its rows. */

type Account = Awaited<ReturnType<typeof signIn>>;

const expense = (id: string, amount: number, payer: string, among: string[]) => {
  const each = Math.floor(amount / among.length);
  return {
    id, title: 'Groceries', amount, spentOn: '2026-12-01',
    payers: [{ memberId: payer, amount }],
    splits: among.map((memberId, i) => ({ memberId, amount: i === 0 ? amount - each * (among.length - 1) : each })),
  };
};

async function group(owner: Account, members: { id: string; name: string; userId?: string; phone?: string; upi?: string }[] = [], name = 'Flat') {
  const g = uuid();
  const mine = uuid();
  await api().post('/v1/groups').set(owner.auth).send({ id: g, myMemberId: mine, name, members }).expect(201);
  return { g, mine };
}

/** Two people who once shared a group: the second joined the first's group from its link. */
async function acquainted() {
  const asha = await signIn(undefined, 'Asha');
  const ravi = await signIn(undefined, 'Ravi');
  const { g } = await group(asha, [], 'Old trip');
  const inv = await api().post(`/v1/groups/${g}/invites`).set(asha.auth).expect(201);
  await api().post(`/v1/invites/${inv.body.code}/accept`).set(ravi.auth).send({}).expect(201);
  return { asha, ravi };
}

describe('GP5: put into a group without asking', () => {
  it('says who did it, and lets you leave whatever it says you owe; your place stays with its balance', async () => {
    const { asha, ravi } = await acquainted();
    const raviRow = uuid();
    const { g, mine } = await group(asha, [{ id: raviRow, name: 'Ravi', userId: ravi.userId }], 'New flat');
    const list = await api().get('/v1/groups').set(ravi.auth).expect(200);
    const summary = list.body.groups.find((x: { id: string }) => x.id === g);
    expect(summary.addedBy).toEqual({ userId: asha.userId, name: 'Asha' });
    // Groups you joined yourself say nothing.
    expect(list.body.groups.find((x: { id: string }) => x.id !== g).addedBy).toBeNull();

    // Asha says Ravi owes ₹5,000.
    await api().post(`/v1/groups/${g}/expenses`).set(asha.auth).send(expense(uuid(), 1_000_000, mine, [mine, raviRow])).expect(201);
    await api().post(`/v1/groups/${g}/leave`).set(ravi.auth).send({}).expect(200);

    const row = await prisma.groupMember.findUniqueOrThrow({ where: { id: raviRow } });
    expect(row.userId).toBeNull();
    expect(row.leftAt).toBeNull();
    expect(Number(row.net)).toBe(-500_000);
    // Gone from Ravi's list; the group's sums are untouched for Asha.
    const after = await api().get('/v1/groups').set(ravi.auth).expect(200);
    expect(after.body.groups.some((x: { id: string }) => x.id === g)).toBe(false);
    const b = await api().get(`/v1/groups/${g}/balances`).set(asha.auth).expect(200);
    expect(b.body.members.find((m: { memberId: string }) => m.memberId === mine).net).toBe(500_000);
  });

  it('a group you kept is like any other: settle up first', async () => {
    const { asha, ravi } = await acquainted();
    const raviRow = uuid();
    const { g, mine } = await group(asha, [{ id: raviRow, name: 'Ravi', userId: ravi.userId }]);
    await api().post(`/v1/groups/${g}/keep`).set(ravi.auth).expect(200);
    const list = await api().get('/v1/groups').set(ravi.auth).expect(200);
    expect(list.body.groups.find((x: { id: string }) => x.id === g).addedBy).toBeNull();
    await api().post(`/v1/groups/${g}/expenses`).set(asha.auth).send(expense(uuid(), 200_000, mine, [mine, raviRow])).expect(201);
    await api().post(`/v1/groups/${g}/leave`).set(ravi.auth).send({}).expect(409);
  });

  it('adding an expense yourself keeps the group', async () => {
    const { asha, ravi } = await acquainted();
    const raviRow = uuid();
    const { g, mine } = await group(asha, [{ id: raviRow, name: 'Ravi', userId: ravi.userId }]);
    await api().post(`/v1/groups/${g}/expenses`).set(ravi.auth).send(expense(uuid(), 200_000, raviRow, [mine, raviRow])).expect(201);
    const row = await prisma.groupMember.findUniqueOrThrow({ where: { id: raviRow } });
    expect(row.acceptedAt).not.toBeNull();
  });

  it('a block stops them putting you in a group, without saying so; unblocking undoes it', async () => {
    const { asha, ravi } = await acquainted();
    const { g } = await group(asha, [{ id: uuid(), name: 'Ravi', userId: ravi.userId }]);
    const left = await api().post(`/v1/groups/${g}/leave`).set(ravi.auth).send({ block: true }).expect(200);
    expect(left.body.blocked).toBe(true);
    const blocked = await api().get('/v1/people/blocked').set(ravi.auth).expect(200);
    expect(blocked.body.people).toMatchObject([{ userId: asha.userId, name: 'Asha' }]);

    const again = await api().post('/v1/groups').set(asha.auth)
      .send({ id: uuid(), myMemberId: uuid(), name: 'Again', members: [{ id: uuid(), name: 'Ravi', userId: ravi.userId }] });
    expect(again.status).toBe(403);
    expect(again.body.error.message).toContain('invite link');
    const { g: other } = await group(asha);
    await api().post(`/v1/groups/${other}/members`).set(asha.auth).send({ id: uuid(), name: 'Ravi', userId: ravi.userId }).expect(403);

    await api().delete(`/v1/people/${asha.userId}/block`).set(ravi.auth).expect(200);
    await api().post(`/v1/groups/${other}/members`).set(asha.auth).send({ id: uuid(), name: 'Ravi', userId: ravi.userId }).expect(201);
    // Blocking from People works the same way.
    await api().put(`/v1/people/${asha.userId}/block`).set(ravi.auth).expect(200);
    expect((await api().get('/v1/people/blocked').set(ravi.auth)).body.people).toHaveLength(1);
    // Only someone you've shared a group with.
    const stranger = await signIn(undefined, 'Stranger');
    await api().put(`/v1/people/${stranger.userId}/block`).set(ravi.auth).expect(404);
    await api().put(`/v1/people/${ravi.userId}/block`).set(ravi.auth).expect(400);
  });

  it('someone who never kept the group does not take it over when the owner leaves', async () => {
    const { asha, ravi } = await acquainted();
    const joiner = await signIn(undefined, 'Joiner');
    const { g } = await group(asha, [{ id: uuid(), name: 'Ravi', userId: ravi.userId }]);
    const inv = await api().post(`/v1/groups/${g}/invites`).set(asha.auth).expect(201);
    const joined = await api().post(`/v1/invites/${inv.body.code}/accept`).set(joiner.auth).send({}).expect(201);
    await api().post(`/v1/groups/${g}/leave`).set(asha.auth).send({}).expect(200);
    const owner = await prisma.groupMember.findFirstOrThrow({ where: { groupId: g, role: 'owner', leftAt: null } });
    expect(owner.id).toBe(joined.body.memberId);
  });
});

describe('GP6: a UPI ID changed by someone else', () => {
  it('says who changed it and when; joining as the place clears it', async () => {
    const owner = await signIn(undefined, 'Asha');
    const place = uuid();
    const { g, mine } = await group(owner, [{ id: place, name: 'Kabir', upi: 'kabir@okaxis' }]);
    await api().patch(`/v1/groups/${g}/members/${place}`).set(owner.auth).send({ upi: 'kabir.new@ybl' }).expect(200);
    const detail = await api().get(`/v1/groups/${g}`).set(owner.auth).expect(200);
    const row = detail.body.members.find((m: { id: string }) => m.id === place);
    expect(row.contactChangedBy).toBe(mine);
    expect(row.contactChangedAt).toBeTruthy();
    const changes = await api().get(`/v1/groups/${g}/changes?since=0`).set(owner.auth).expect(200);
    expect(changes.body.members.find((m: { id: string }) => m.id === place).contactChangedBy).toBe(mine);

    const kabir = await signIn(undefined, 'Kabir');
    const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    await api().post(`/v1/invites/${inv.body.code}/accept`).set(kabir.auth).send({ memberId: place }).expect(201);
    const joined = await prisma.groupMember.findUniqueOrThrow({ where: { id: place } });
    expect(joined.contactChangedBy).toBeNull();
  });
});

describe('GP10, GP11: limits and names', () => {
  it('GP10: joining a full group from its link is refused, with the limit', async () => {
    const owner = await signIn(undefined, 'Asha');
    const { g } = await group(owner, Array.from({ length: 99 }, (_, i) => ({ id: uuid(), name: `P${i}` })));
    const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    const late = await signIn(undefined, 'Late');
    const res = await api().post(`/v1/invites/${inv.body.code}/accept`).set(late.auth).send({});
    expect(res.status).toBe(400);
    expect(res.body.error.message).toContain('100 people');
  });

  it('GP11: a UPI ID, phone number and name are checked as on the profile', async () => {
    const owner = await signIn(undefined, 'Asha');
    const { g } = await group(owner);
    const add = (m: Record<string, unknown>) => api().post(`/v1/groups/${g}/members`).set(owner.auth).send({ id: uuid(), ...m });
    expect((await add({ name: 'Bo', upi: 'not a upi' })).status).toBe(400);
    expect((await add({ name: 'Bo', phone: 'call me' })).status).toBe(400);
    expect((await add({ name: 'Bo\nBo' })).status).toBe(400);
    expect((await add({ name: '...' })).status).toBe(400);
    await add({ name: 'Bo', upi: 'bo@okaxis', phone: '+91 98765-43210' }).expect(201);
    // Empty is "none".
    const blank = await add({ name: 'Cy', upi: '', phone: '' }).expect(201);
    expect(blank.body.member).toMatchObject({ upi: null, phone: null });
  });

  it('GP11: two places with one name each carry a hint on "which one are you?"', async () => {
    const owner = await signIn(undefined, 'Asha');
    const { g } = await group(owner, [
      { id: uuid(), name: 'Rahul', phone: '9876543210' },
      { id: uuid(), name: 'rahul ', upi: 'rahul.s@okicici' },
      { id: uuid(), name: 'Meena' },
    ]);
    const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    const someone = await signIn(undefined, 'Someone');
    const preview = await api().get(`/v1/invites/${inv.body.code}`).set(someone.auth).expect(200);
    const hints = Object.fromEntries(preview.body.members.map((m: { name: string; hint: string | null }) => [m.name, m.hint]));
    expect(hints.Rahul).toBe('phone ending 10');
    expect(hints.rahul).toBe('UPI ra…@okicici');
    expect(hints.Meena).toBeNull();
    expect(sameNameHint({ phone: null, upi: null, createdAt: new Date('2026-03-04T10:00:00Z') })).toBe('added 4 Mar');
  });
});

describe('GP12: a link made earlier', () => {
  it('is checked before it is shared again', async () => {
    const owner = await signIn(undefined, 'Asha');
    const place = uuid();
    const { g } = await group(owner, [{ id: place, name: 'Kabir' }]);
    const first = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
    expect((await api().get(`/v1/groups/${g}/invites/${first.body.code}`).set(owner.auth).expect(200)).body.live).toBe(true);
    await api().post(`/v1/groups/${g}/invites/reset`).set(owner.auth).expect(201);
    expect((await api().get(`/v1/groups/${g}/invites/${first.body.code}`).set(owner.auth).expect(200)).body.live).toBe(false);

    const personal = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).send({ memberId: place }).expect(201);
    expect((await api().get(`/v1/groups/${g}/invites/${personal.body.code}`).set(owner.auth)).body.live).toBe(true);
    const kabir = await signIn(undefined, 'Kabir');
    await api().post(`/v1/invites/${personal.body.code}/accept`).set(kabir.auth).send({}).expect(201);
    expect((await api().get(`/v1/groups/${g}/invites/${personal.body.code}`).set(owner.auth)).body.live).toBe(false);
    // Someone else's group's link says nothing.
    const stranger = await signIn();
    await api().get(`/v1/groups/${g}/invites/${first.body.code}`).set(stranger.auth).expect(403);
  });
});

describe('GE12: a long-lived group on a new phone', () => {
  it('a three-year flat share comes down in pages, every row once', async () => {
    const owner = await signIn(undefined, 'Asha');
    const people = [uuid(), uuid(), uuid()];
    const { g, mine } = await group(owner, people.map((id, i) => ({ id, name: `Flatmate ${i + 1}` })));
    const all = [mine, ...people];
    // 36 months: 35 expenses and 4 settle-ups a month, so the two kinds interleave in the feed.
    const months = 36, perMonth = 35, settlesPerMonth = 4;
    for (let m = 0; m < months; m++) {
      const spentOn = `${2024 + Math.floor(m / 12)}-${String((m % 12) + 1).padStart(2, '0')}-15`;
      const rows = Array.from({ length: perMonth }, () => ({ id: uuid(), groupId: g, title: 'Groceries', amount: 40_000n, spentOn, createdBy: owner.userId }));
      await prisma.expense.createMany({ data: rows });
      await prisma.expensePayer.createMany({ data: rows.map((e, i) => ({ expenseId: e.id, memberId: all[i % 4]!, amount: 40_000n })) });
      await prisma.expenseSplit.createMany({ data: rows.flatMap((e) => all.map((memberId) => ({ expenseId: e.id, memberId, amount: 10_000n }))) });
      await prisma.settlement.createMany({
        data: Array.from({ length: settlesPerMonth }, (_, i) => ({ id: uuid(), groupId: g, fromMember: all[(i + 1) % 4]!, toMember: all[i % 4]!, amount: 5_000n, createdBy: owner.userId })),
      });
    }
    const total = months * (perMonth + settlesPerMonth);

    const seen = new Set<string>();
    let cursor = 0, pages = 0, slowest = 0, more = true;
    while (more) {
      const started = Date.now();
      const res = await api().post('/v1/groups/changes').set(owner.auth).send({ since: { [g]: cursor }, limit: 500 }).expect(200);
      slowest = Math.max(slowest, Date.now() - started);
      const page = res.body.groups[g];
      expect(page.expenses.length + page.settlements.length).toBeLessThanOrEqual(500);
      // Members aren't paged: they all come with the first page, before any expense names them.
      if (pages === 0) expect(page.members).toHaveLength(4);
      for (const row of [...page.expenses, ...page.settlements]) {
        expect(seen.has(row.id)).toBe(false);
        seen.add(row.id);
      }
      expect(page.cursor).toBeGreaterThan(cursor);
      cursor = page.cursor;
      more = page.more;
      pages++;
      expect(pages).toBeLessThan(10);
    }
    expect(seen.size).toBe(total);
    expect(pages).toBe(Math.ceil(total / 500));
    // Nothing new after the last page.
    const after = await api().post('/v1/groups/changes').set(owner.auth).send({ since: { [g]: cursor }, limit: 500 }).expect(200);
    expect(after.body.groups[g]).toMatchObject({ expenses: [], settlements: [], members: [], more: false, cursor });
    // Measured: each page well inside a phone's patience.
    expect(slowest).toBeLessThan(5_000);

    // An older app (no limit) still gets everything in one reply.
    const old = await api().get(`/v1/groups/${g}/changes?since=0`).set(owner.auth).expect(200);
    expect(old.body.expenses.length + old.body.settlements.length).toBe(total);
    expect(old.body.more).toBeUndefined();
  }, 60_000);
});
