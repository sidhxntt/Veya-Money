import { describe, expect, it } from 'vitest';
import { api, signIn, uuid } from './helpers.js';

/** Edge cases from "Veya Money: deeper edge cases", third round (sync, saving and offline); the ids are its rows. */

async function group(owner: Awaited<ReturnType<typeof signIn>>, name = 'Flat') {
  const g = uuid();
  const mine = uuid();
  const res = await api().post('/v1/groups').set(owner.auth).send({ id: g, myMemberId: mine, name, members: [] }).expect(201);
  return { g, mine, version: res.body.group.version as number };
}

async function join(owner: Awaited<ReturnType<typeof signIn>>, g: string, name: string) {
  const person = await signIn(undefined, name);
  const inv = await api().post(`/v1/groups/${g}/invites`).set(owner.auth).expect(201);
  await api().post(`/v1/invites/${inv.body.code}/accept`).set(person.auth).send({}).expect(201);
  const summary = await api().get('/v1/groups').set(person.auth).expect(200);
  const memberId = summary.body.groups.find((x: { id: string }) => x.id === g).myMemberId as string;
  return { ...person, memberId };
}

describe('OP5: the Idempotency-Key and the body it came with', () => {
  it('replays the first answer for the same body, and refuses the same key with a different body', async () => {
    const user = await signIn(undefined, 'Asha');
    const key = uuid();
    const change = (title: string) => ({ changes: [{ entity: 'goal', id: 'g1', op: 'upsert', data: { id: 'g1', name: title, target: 100_000, saved: 0 } }] });
    const first = await api().post('/v1/sync/push').set(user.auth).set('Idempotency-Key', key).send(change('Bike')).expect(200);
    const again = await api().post('/v1/sync/push').set(user.auth).set('Idempotency-Key', key).send(change('Bike')).expect(200);
    expect(again.headers['idempotent-replay']).toBe('true');
    expect(again.body).toEqual(first.body);
    const other = await api().post('/v1/sync/push').set(user.auth).set('Idempotency-Key', key).send(change('Laptop'));
    expect(other.status).toBe(422);
    expect(other.body.error.code).toBe('idempotency_mismatch');
  });
});

describe('SY7: two members change the group settings at once', () => {
  it('a change sent on an old version comes back as a conflict holding the server copy', async () => {
    const owner = await signIn(undefined, 'Asha');
    const { g, version } = await group(owner);
    expect(version).toBe(1);
    const other = await join(owner, g, 'Bilal');

    const a = await api().patch(`/v1/groups/${g}`).set(owner.auth).send({ extra: { meta: 'Goa', presence: {} }, baseVersion: 1 }).expect(200);
    expect(a.body.group.version).toBe(2);
    const b = await api().patch(`/v1/groups/${g}`).set(other.auth).send({ extra: { meta: 'Old', defaults: { x: 1 } }, baseVersion: 1 });
    expect(b.status).toBe(409);
    expect(b.body.error.details.server.version).toBe(2);
    expect(b.body.error.details.server.extra).toEqual({ meta: 'Goa', presence: {} });
    // Sent again on the version it was given: saved.
    await api().patch(`/v1/groups/${g}`).set(other.auth).send({ extra: { meta: 'Goa', defaults: { x: 1 } }, baseVersion: 2 }).expect(200);
    // An app that sends no version saves as before (the last one wins), and the change feed carries the version.
    await api().patch(`/v1/groups/${g}`).set(owner.auth).send({ name: 'Flat 2' }).expect(200);
    const feed = await api().get(`/v1/groups/${g}/changes?since=0`).set(owner.auth).expect(200);
    expect(feed.body.group.version).toBe(4);
    expect(feed.body.group.name).toBe('Flat 2');
  });
});

describe('SY8: a group you are no longer in', () => {
  it('the change feed says why: taken out, deleted, or left', async () => {
    const owner = await signIn(undefined, 'Asha');
    const removedFrom = await group(owner, 'Trip');
    const deleted = await group(owner, 'Party');
    const leftFrom = await group(owner, 'Office');
    const kept = await group(owner, 'Home');
    const ravi = await join(owner, removedFrom.g, 'Ravi');
    const inParty = await api().post(`/v1/groups/${deleted.g}/invites`).set(owner.auth).expect(201);
    await api().post(`/v1/invites/${inParty.body.code}/accept`).set(ravi.auth).send({}).expect(201);
    const inOffice = await api().post(`/v1/groups/${leftFrom.g}/invites`).set(owner.auth).expect(201);
    await api().post(`/v1/invites/${inOffice.body.code}/accept`).set(ravi.auth).send({}).expect(201);
    const inHome = await api().post(`/v1/groups/${kept.g}/invites`).set(owner.auth).expect(201);
    await api().post(`/v1/invites/${inHome.body.code}/accept`).set(ravi.auth).send({}).expect(201);

    await api().delete(`/v1/groups/${removedFrom.g}/members/${ravi.memberId}`).set(owner.auth).expect(200);
    await api().delete(`/v1/groups/${deleted.g}`).set(owner.auth).expect(200);
    await api().post(`/v1/groups/${leftFrom.g}/leave`).set(ravi.auth).expect(200);

    const stranger = uuid();
    const since = { [removedFrom.g]: 0, [deleted.g]: 0, [leftFrom.g]: 0, [kept.g]: 0, [stranger]: 0 };
    const res = await api().post('/v1/groups/changes').set(ravi.auth).send({ since }).expect(200);
    expect(Object.keys(res.body.groups)).toEqual([kept.g]);
    expect(res.body.gone[removedFrom.g]).toEqual({ name: 'Trip', reason: 'removed' });
    expect(res.body.gone[deleted.g]).toEqual({ name: 'Party', reason: 'deleted' });
    expect(res.body.gone[leftFrom.g]).toEqual({ name: 'Office', reason: 'left' });
    // A group you were never in says nothing, not even its name.
    expect(res.body.gone[stranger]).toBeUndefined();
  });
});
