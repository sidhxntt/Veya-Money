import { afterEach, describe, expect, it } from 'vitest';
import { config } from '../src/config.js';
import { seal, unseal } from '../src/lib/seal.js';
import { indiaDay, pastDay } from '../src/lib/validate.js';
import { mergePreview } from '../src/services/merge.js';
import { api, signIn, uuid } from './helpers.js';

/** Edge cases from "Veya Money: deeper edge cases" (dates and accounts); the ids in each name are its rows. */

describe('dates', () => {
  it("DT4: indiaDay is India's date, whatever the server's own zone", () => {
    // 20:00 UTC on 31 Dec is 01:30 on 1 Jan in India.
    const now = Date.UTC(2026, 11, 31, 20, 0);
    expect(indiaDay(0, now)).toBe('2027-01-01');
    expect(indiaDay(1, now)).toBe('2027-01-02');
    expect(indiaDay(-1, Date.UTC(2026, 11, 1, 10, 0))).toBe('2026-11-30');
  });

  it('DT4: a day is taken up to tomorrow in India, not after', () => {
    expect(pastDay.safeParse(indiaDay(0)).success).toBe(true);
    expect(pastDay.safeParse(indiaDay(1)).success).toBe(true);
    expect(pastDay.safeParse(indiaDay(2)).success).toBe(false);
    expect(pastDay.safeParse('2026-01-15').success).toBe(true);
  });

  it('DT4: a group expense dated more than a day ahead is refused', async () => {
    const owner = await signIn(undefined, 'Asha');
    const g = uuid();
    const mine = uuid();
    await api().post('/v1/groups').set(owner.auth).send({ id: g, myMemberId: mine, name: 'Flat', members: [] }).expect(201);
    const expense = (spentOn: string) => ({
      id: uuid(), title: 'Dinner', amount: 10_000, spentOn,
      payers: [{ memberId: mine, amount: 10_000 }], splits: [{ memberId: mine, amount: 10_000 }],
    });
    const ahead = await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send(expense(indiaDay(5)));
    expect(ahead.status).toBe(400);
    await api().post(`/v1/groups/${g}/expenses`).set(owner.auth).send(expense(indiaDay(0))).expect(201);
  });
});

describe('accounts', () => {
  it('AC6: the merge preview counts what moves, what would show twice and what is dropped', async () => {
    const kept = await signIn(undefined, 'Asha');
    const other = await signIn(undefined, 'Asha (Google)');
    await api().post('/v1/sync/push').set(kept.auth).send({ changes: [
      { entity: 'txn', id: 'k-1', op: 'upsert', data: { total: 25_000, kind: 'expense', title: 'Swiggy', day: 3, inMonth: '2026-12' } },
      { entity: 'bill', id: 'k-bill', op: 'upsert', data: { name: 'Rent', amount: 2_000_000, due: 5 } },
      { entity: 'plan', id: 'me', op: 'upsert', data: { style: 'kept' } },
    ] }).expect(200);
    await api().post('/v1/sync/push').set(other.auth).send({ changes: [
      // The same Swiggy payment, logged on the other account too.
      { entity: 'txn', id: 'o-1', op: 'upsert', data: { total: 25_000, kind: 'expense', title: 'Swiggy', day: 3, inMonth: '2026-12' } },
      { entity: 'txn', id: 'o-2', op: 'upsert', data: { total: 9_900, kind: 'expense', title: 'Chai', day: 4, inMonth: '2026-12' } },
      { entity: 'bill', id: 'o-bill', op: 'upsert', data: { name: 'rent ', amount: 2_000_000, due: 5 } },
      { entity: 'goal', id: 'o-goal', op: 'upsert', data: { name: 'Goa', target: 100_000, saved: 0 } },
      { entity: 'plan', id: 'me', op: 'upsert', data: { style: 'dropped' } },
      { entity: 'settings', id: 'me', op: 'upsert', data: { from: 'other' } },
    ] }).expect(200);
    await api().post('/v1/groups').set(other.auth).send({ id: uuid(), myMemberId: uuid(), name: 'Trip', members: [] }).expect(201);

    const preview = await mergePreview(kept.userId, other.userId);
    expect(preview).toEqual({
      payments: 2,
      records: 3,
      groups: 1,
      doubled: { payments: 1, named: 1 },
      dropped: { plan: 1 },
    });
  });
});

describe('sealed secrets', () => {
  const saved = { ...config };
  afterEach(() => { Object.assign(config, saved); });

  it('AC7: with a seal key of its own, a secret survives a new JWT_SECRET, and older ones still open', () => {
    const before = seal('apple-refresh-old');  // sealed with the JWT_SECRET key, before SEAL_KEY was set
    Object.assign(config, { SEAL_KEY: 's'.repeat(64) });
    const sealed = seal('apple-refresh-new');
    expect(unseal(sealed)).toBe('apple-refresh-new');
    expect(unseal(before)).toBe('apple-refresh-old');
    // JWT_SECRET rotated: what was sealed with SEAL_KEY still opens.
    Object.assign(config, { JWT_SECRET: 'r'.repeat(64) });
    expect(unseal(sealed)).toBe('apple-refresh-new');
    expect(unseal('not.a.secret')).toBeNull();
  });
});
