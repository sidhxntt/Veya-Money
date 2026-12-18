import { describe, expect, it } from 'vitest';
import { rollForward, type SeedData } from '../src/lib/demoSeed.js';

const seed = (): SeedData => ({
  user: { phone: '+910000000000', name: 'Demo', upi: null, gender: 'm', birthYear: null },
  records: [
    { entity: 'txn', id: 't1', data: { inMonth: '2026-10', monthsAgo: 1, day: 30 } },
    { entity: 'txn', id: 't2', data: { inMonth: '2026-11', monthsAgo: 0, day: 28 } },
    { entity: 'plan', id: 'p', data: { goalDates: { go1: '2026-12' }, balances: { hdfc: { inMonth: '2026-11', amount: 5 } } } },
  ],
  groups: [{
    id: 'g', name: 'Flat', colorIndex: 0, tripMode: false, simplifyDebts: true, defaultSplit: 'equal', countInSpending: true,
    hasKitty: false, budget: null, extra: {}, members: [],
    expenses: [
      { id: 'e1', title: 'Rent', amount: 1, category: 'Bills', spentOn: '2026-10-31', method: null, note: '', items: [], extra: {}, payers: [], splits: [] },
      { id: 'e2', title: 'Food', amount: 1, category: 'Food', spentOn: '2026-11-25', method: null, note: '', items: [], extra: {}, payers: [], splits: [] },
    ],
    settlements: [{ id: 's', fromMember: 'a', toMember: 'b', amount: 1, method: null, note: '', extra: { inMonth: '2026-11', day: 2 } }],
  }],
});

describe('demo seed rolled forward', () => {
  it('moves the file’s "this month" to today’s month, and nothing past today', () => {
    const out = rollForward(seed(), new Date('2026-12-18T06:00:00Z'));
    const data = out.records.map((r) => r.data as Record<string, unknown>);
    expect(data[0]).toMatchObject({ inMonth: '2026-11', day: 30 });
    // The file's month ran to the 28th; spread over the 1st to the 18th.
    expect(data[1]).toMatchObject({ inMonth: '2026-12', day: 18 });
    expect(data[2]).toMatchObject({ goalDates: { go1: '2027-01' }, balances: { hdfc: { inMonth: '2026-12' } } });
    expect(out.groups[0]!.expenses.map((e) => e.spentOn)).toEqual(['2026-11-30', '2026-12-16']);
    expect(out.groups[0]!.settlements[0]!.extra).toEqual({ inMonth: '2026-12', day: 1 });
  });

  it('leaves the file as it is on its own last day', () => {
    const out = rollForward(seed(), new Date('2026-11-28T06:00:00Z'));
    expect(out.groups[0]!.expenses.map((e) => e.spentOn)).toEqual(['2026-10-31', '2026-11-25']);
  });
});
