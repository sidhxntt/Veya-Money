import { describe, expect, it } from 'vitest';
import { api, signIn } from './helpers.js';

const bill = (over: object = {}) => ({ name: 'ACT Fibernet', amount: 118_000, due: 15, paid: false, ...over });

describe('sync', () => {
  it('pushes, pulls from a cursor, and only returns newer changes', async () => {
    const s = await signIn();
    const push = await api().post('/v1/sync/push').set(s.auth).send({
      changes: [
        { entity: 'bill', id: 'b1', op: 'upsert', data: bill() },
        { entity: 'goal', id: 'g1', op: 'upsert', data: { name: 'Goa', target: 5_000_000, saved: 0, extra: 'kept' } },
      ],
    }).expect(200);
    expect(push.body.applied).toHaveLength(2);

    const first = await api().get('/v1/sync/pull?since=0').set(s.auth).expect(200);
    expect(first.body.changes.map((c: { id: string }) => c.id).sort()).toEqual(['b1', 'g1']);
    expect(first.body.changes.find((c: { id: string }) => c.id === 'g1').data.extra).toBe('kept');

    await api().post('/v1/sync/push').set(s.auth).send({ changes: [{ entity: 'bill', id: 'b1', op: 'upsert', data: bill({ paid: true }) }] }).expect(200);
    const next = await api().get(`/v1/sync/pull?since=${first.body.cursor}`).set(s.auth).expect(200);
    expect(next.body.changes).toHaveLength(1);
    expect(next.body.changes[0]).toMatchObject({ id: 'b1', version: 2, data: { paid: true } });
  });

  it("keeps the term cover answer when an older app saves the picture without it", async () => {
    const s = await signIn();
    const save = (data: object) => api().post('/v1/sync/push').set(s.auth)
      .send({ changes: [{ entity: 'picture', id: 'me', op: 'upsert', data }] }).expect(200);
    const read = async () => (await api().get('/v1/sync/pull?since=0').set(s.auth).expect(200))
      .body.changes.find((c: { entity: string }) => c.entity === 'picture').data;

    await save({ holdings: {}, termCover: 1 });
    await save({ holdings: { gold: { amount: 50_000_00 } } }); // an app from before term cover
    expect(await read()).toMatchObject({ holdings: { gold: { amount: 50_000_00 } }, termCover: 1 });

    await save({ holdings: {}, termCover: null }); // a current app clearing the answer
    expect((await read()).termCover).toBeNull();
  });

  it("keeps each person's data separate", async () => {
    const a = await signIn();
    const b = await signIn();
    await api().post('/v1/sync/push').set(a.auth).send({ changes: [{ entity: 'bill', id: 'private', op: 'upsert', data: bill() }] }).expect(200);
    const pulled = await api().get('/v1/sync/pull?since=0').set(b.auth).expect(200);
    expect(pulled.body.changes).toHaveLength(0);
  });

  it('reports a conflict when the base version is stale, and applies nothing for it', async () => {
    const s = await signIn();
    const c = (data: object, baseVersion?: number) => ({ changes: [{ entity: 'bill', id: 'x', op: 'upsert', data, baseVersion }] });
    await api().post('/v1/sync/push').set(s.auth).send(c(bill())).expect(200);
    await api().post('/v1/sync/push').set(s.auth).send(c(bill({ amount: 120_000 }), 1)).expect(200); // now v2
    const stale = await api().post('/v1/sync/push').set(s.auth).send(c(bill({ amount: 999_00 }), 1)).expect(200);
    expect(stale.body.applied).toHaveLength(0);
    expect(stale.body.conflicts[0].server).toMatchObject({ version: 2, data: { amount: 120_000 } });
  });

  it('soft-deletes so other devices hear about it', async () => {
    const s = await signIn();
    await api().post('/v1/sync/push').set(s.auth).send({ changes: [{ entity: 'bill', id: 'gone', op: 'upsert', data: bill() }] }).expect(200);
    const before = await api().get('/v1/sync/pull?since=0').set(s.auth);
    await api().post('/v1/sync/push').set(s.auth).send({ changes: [{ entity: 'bill', id: 'gone', op: 'delete' }] }).expect(200);
    const after = await api().get(`/v1/sync/pull?since=${before.body.cursor}`).set(s.auth).expect(200);
    expect(after.body.changes[0]).toMatchObject({ id: 'gone', deleted: true });
  });

  it('skips an invalid change, applies the rest, and says which and why (edge case C12)', async () => {
    const s = await signIn();
    const res = await api().post('/v1/sync/push').set(s.auth).send({
      changes: [
        { entity: 'bill', id: 'ok', op: 'upsert', data: bill() },
        { entity: 'bill', id: 'bad', op: 'upsert', data: { name: 'x', amount: 12.5, due: 40 } },
        // ₹10 crore and one paisa: above the limit.
        { entity: 'txn', id: 'huge', op: 'upsert', data: { total: 10_000_000_001, kind: 'expense' } },
        { entity: 'txn', id: 'empty', op: 'upsert' },
        { entity: 'txn', id: 'fine', op: 'upsert', data: { total: 10_000_000_000, kind: 'expense' } },
      ],
    }).expect(200);
    expect(res.body.applied.map((a: { id: string }) => a.id).sort()).toEqual(['fine', 'ok']);
    expect(res.body.rejected.map((r: { id: string }) => r.id).sort()).toEqual(['bad', 'empty', 'huge']);
    expect(res.body.rejected.find((r: { id: string }) => r.id === 'huge').reason).toBe('total: an amount above ₹10 crore');
    const pulled = await api().get('/v1/sync/pull?since=0').set(s.auth);
    expect(pulled.body.changes.map((c: { id: string }) => c.id).sort()).toEqual(['fine', 'ok']);

    // Every change invalid: nothing written, and still an answer the app can read.
    const none = await api().post('/v1/sync/push').set(s.auth).send({
      changes: [{ entity: 'txn', id: 'huge', op: 'upsert', data: { total: 20_000_000_000, kind: 'expense' } }],
    }).expect(200);
    expect(none.body).toMatchObject({ applied: [], conflicts: [] });
    expect(none.body.rejected).toHaveLength(1);
  });

  it('replays the first response for a repeated Idempotency-Key', async () => {
    const s = await signIn();
    const send = () => api().post('/v1/sync/push').set({ ...s.auth, 'Idempotency-Key': 'push-1' })
      .send({ changes: [{ entity: 'bill', id: 'once', op: 'upsert', data: bill() }] });
    const first = await send().expect(200);
    const second = await send().expect(200);
    expect(second.headers['idempotent-replay']).toBe('true');
    expect(second.body).toEqual(first.body);
    const pulled = await api().get('/v1/sync/pull?since=0').set(s.auth);
    expect(pulled.body.changes[0].version).toBe(1);
  });
});
