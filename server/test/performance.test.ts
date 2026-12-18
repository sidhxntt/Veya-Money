import { describe, expect, it } from 'vitest';
import { config } from '../src/config.js';
import { prisma } from '../src/lib/db.js';
import { nets } from '../src/services/balances.js';
import { api, signIn, uuid } from './helpers.js';

const today = '2026-11-12';

/** What the stored nets should be: every expense and settle-up added up from scratch. */
async function netsFromHistory(groupId: string) {
  const [members, expenses, settles] = await Promise.all([
    prisma.groupMember.findMany({ where: { groupId } }),
    prisma.expense.findMany({ where: { groupId, deleted: false }, include: { payers: true, splits: true } }),
    prisma.settlement.findMany({ where: { groupId, deleted: false } }),
  ]);
  return Object.fromEntries(nets(
    members.map((m) => m.id),
    expenses.map((e) => ({
      payers: e.payers.map((p) => ({ memberId: p.memberId, amount: Number(p.amount) })),
      splits: e.splits.map((s) => ({ memberId: s.memberId, amount: Number(s.amount) })),
    })),
    settles.map((s) => ({ from: s.fromMember, to: s.toMember, amount: Number(s.amount) })),
  ));
}

async function storedNets(groupId: string) {
  const members = await prisma.groupMember.findMany({ where: { groupId } });
  return Object.fromEntries(members.map((m) => [m.id, Number(m.net)]));
}

describe('stored balances', () => {
  it('stay equal to adding up the history through adds, edits, deletes and settle-ups', async () => {
    const s = await signIn(undefined, 'Aarav');
    const g = uuid();
    const m = { me: uuid(), priya: uuid(), rohan: uuid() };
    await api().post('/v1/groups').set(s.auth).send({
      id: g, myMemberId: m.me, name: 'Flat',
      members: [{ id: m.priya, name: 'Priya' }, { id: m.rohan, name: 'Rohan' }],
    }).expect(201);
    const expense = (id: string, amount: number, payer: string) => ({
      id, title: 'Groceries', amount, spentOn: today, payers: [{ memberId: payer, amount }],
      splits: [{ memberId: m.me, amount: amount - 2 * Math.floor(amount / 3) },
        { memberId: m.priya, amount: Math.floor(amount / 3) }, { memberId: m.rohan, amount: Math.floor(amount / 3) }],
    });

    const e1 = uuid();
    const e2 = uuid();
    await api().post(`/v1/groups/${g}/expenses`).set(s.auth).send(expense(e1, 90_000, m.me)).expect(201);
    await api().post(`/v1/groups/${g}/expenses`).set(s.auth).send(expense(e2, 30_000, m.priya)).expect(201);
    expect(await storedNets(g)).toEqual(await netsFromHistory(g));

    const { id: _id, ...edit } = expense(e1, 120_000, m.rohan);
    await api().patch(`/v1/groups/${g}/expenses/${e1}`).set(s.auth).send(edit).expect(200);
    expect(await storedNets(g)).toEqual(await netsFromHistory(g));

    const settle = uuid();
    await api().post(`/v1/groups/${g}/settlements`).set(s.auth).send({ id: settle, fromMember: m.me, toMember: m.rohan, amount: 10_000 }).expect(201);
    expect(await storedNets(g)).toEqual(await netsFromHistory(g));

    await api().delete(`/v1/groups/${g}/expenses/${e2}`).set(s.auth).expect(200);
    await api().delete(`/v1/groups/${g}/settlements/${settle}`).set(s.auth).expect(200);
    expect(await storedNets(g)).toEqual(await netsFromHistory(g));

    // The list reads them straight off: your net and the group's total.
    const list = await api().get('/v1/groups').set(s.auth).expect(200);
    const row = list.body.groups.find((x: { id: string }) => x.id === g);
    expect(row).toMatchObject({ myMemberId: m.me, myNet: (await netsFromHistory(g))[m.me], total: 120_000, memberCount: 3 });
  });
});

describe('group changes in one request', () => {
  it('returns each of your groups from its own cursor, and leaves out groups you are not in', async () => {
    const s = await signIn();
    const other = await signIn();
    const [a, b, theirs] = [uuid(), uuid(), uuid()];
    for (const id of [a, b]) await api().post('/v1/groups').set(s.auth).send({ id, myMemberId: uuid(), name: 'Mine' }).expect(201);
    await api().post('/v1/groups').set(other.auth).send({ id: theirs, myMemberId: uuid(), name: 'Theirs' }).expect(201);

    const first = await api().post('/v1/groups/changes').set(s.auth).send({ since: { [a]: 0, [b]: 0, [theirs]: 0 } }).expect(200);
    expect(Object.keys(first.body.groups).sort()).toEqual([a, b].sort());
    expect(first.body.groups[a].group.name).toBe('Mine');

    // From the cursor it returned, nothing new.
    const cursor = first.body.groups[a].cursor as number;
    const again = await api().post('/v1/groups/changes').set(s.auth).send({ since: { [a]: cursor } }).expect(200);
    expect(again.body.groups[a]).toMatchObject({ group: null, members: [], expenses: [], settlements: [] });
  });
});

describe('sessions', () => {
  it('rotate on one row, and replaying the previous token after the grace period signs every device out', async () => {
    const s = await signIn();
    let token = s.refreshToken;
    for (let i = 0; i < 3; i++) {
      const r = await api().post('/v1/auth/refresh').send({ refreshToken: token }).expect(200);
      token = r.body.refreshToken;
    }
    expect(await prisma.session.count({ where: { userId: s.userId } })).toBe(1);

    const before = token;
    const r = await api().post('/v1/auth/refresh').send({ refreshToken: before }).expect(200);
    await api().get('/v1/me').set({ Authorization: `Bearer ${r.body.accessToken}` }).expect(200);
    const past = new Date(Date.now() - (config.REFRESH_REUSE_GRACE_SECONDS + 5) * 1000);
    await prisma.session.updateMany({ where: { userId: s.userId }, data: { rotatedAt: past } });
    await api().post('/v1/auth/refresh').send({ refreshToken: before }).expect(401);
    await api().post('/v1/auth/refresh').send({ refreshToken: r.body.refreshToken }).expect(401);
    await api().get('/v1/me').set(s.auth).expect(401);
  });
});

describe('Idempotency-Key', () => {
  it('runs a write once, and answers a copy that arrives while it runs with 409', async () => {
    const s = await signIn();
    const key = `k-${uuid()}`;
    const push = { changes: [{ entity: 'txn', id: uuid(), op: 'upsert', data: { total: 100, kind: 'expense' } }] };
    // Another copy is mid-way: the key is claimed but has no reply yet.
    await prisma.idempotencyKey.create({ data: { userId: s.userId, key, method: 'POST', path: '/v1/sync/push', status: 0, body: {} } });
    await api().post('/v1/sync/push').set(s.auth).set('Idempotency-Key', key).send(push).expect(409);

    const fresh = `k-${uuid()}`;
    const first = await api().post('/v1/sync/push').set(s.auth).set('Idempotency-Key', fresh).send(push).expect(200);
    const repeat = await api().post('/v1/sync/push').set(s.auth).set('Idempotency-Key', fresh).send(push).expect(200);
    expect(repeat.headers['idempotent-replay']).toBe('true');
    expect(repeat.body).toEqual(first.body);
  });
});

describe('sync push', () => {
  it('writes a whole batch at once, keeps the later of two changes to one record, and reports conflicts', async () => {
    const s = await signIn();
    const id = uuid();
    const first = await api().post('/v1/sync/push').set(s.auth).send({ changes: [
      { entity: 'txn', id, op: 'upsert', data: { total: 100, kind: 'expense', note: 'one' } },
      { entity: 'txn', id, op: 'upsert', data: { total: 200, kind: 'expense', note: 'two' } },
      { entity: 'bill', id: 'rent', op: 'upsert', data: { name: 'Rent', amount: 2_000_000, due: 5 } },
    ] }).expect(200);
    expect(first.body.applied).toHaveLength(3);
    const row = await prisma.record.findUnique({ where: { userId_entity_id: { userId: s.userId, entity: 'txn', id } } });
    expect((row!.data as { note: string }).note).toBe('two');

    // A stale version comes back as a conflict with the server's copy; the rest still goes through.
    const res = await api().post('/v1/sync/push').set(s.auth).send({ changes: [
      { entity: 'txn', id, op: 'upsert', data: { total: 300, kind: 'expense' }, baseVersion: 99 },
      { entity: 'bill', id: 'rent', op: 'delete' },
    ] }).expect(200);
    expect(res.body.conflicts).toEqual([expect.objectContaining({ entity: 'txn', id, server: expect.objectContaining({ version: row!.version }) })]);
    expect(res.body.applied).toEqual([expect.objectContaining({ entity: 'bill', id: 'rent' })]);
  });
});

describe('responses', () => {
  it('are compressed when the phone accepts it', async () => {
    const s = await signIn();
    const changes = Array.from({ length: 40 }, (_, i) => ({
      entity: 'txn', id: `big-${i}`, op: 'upsert', data: { total: 100 * i, kind: 'expense', note: 'Lunch with the team at the usual place' },
    }));
    await api().post('/v1/sync/push').set(s.auth).send({ changes }).expect(200);
    const res = await api().get('/v1/sync/pull?since=0').set(s.auth).set('Accept-Encoding', 'gzip').expect(200);
    expect(res.headers['content-encoding']).toBe('gzip');
  });
});
