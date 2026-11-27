import { describe, expect, it } from 'vitest';
import { nets, pairwise, simplify } from '../src/services/balances.js';

describe('balances', () => {
  const ex = [
    { payers: [{ memberId: 'a', amount: 900 }], splits: [{ memberId: 'a', amount: 300 }, { memberId: 'b', amount: 300 }, { memberId: 'c', amount: 300 }] },
    { payers: [{ memberId: 'b', amount: 600 }], splits: [{ memberId: 'b', amount: 300 }, { memberId: 'c', amount: 300 }] },
  ];

  it('nets always sum to zero', () => {
    const n = nets(['a', 'b', 'c'], ex, [{ from: 'c', to: 'a', amount: 100 }]);
    expect([...n.values()].reduce((s, v) => s + v, 0)).toBe(0);
    expect(Object.fromEntries(n)).toEqual({ a: 500, b: 0, c: -500 });
  });

  it('simplifies to the fewest transfers that settle everyone', () => {
    const n = nets(['a', 'b', 'c'], ex, []);
    const t = simplify(n);
    expect(t).toEqual([{ from: 'c', to: 'a', amount: 600 }]);
    // Applying the transfers zeroes everyone.
    for (const x of t) { n.set(x.from, n.get(x.from)! + x.amount); n.set(x.to, n.get(x.to)! - x.amount); }
    expect([...n.values()].every((v) => v === 0)).toBe(true);
  });

  it('pairwise keeps who-owes-whom as it happened', () => {
    const t = pairwise(ex, []);
    expect(t).toEqual(expect.arrayContaining([
      { from: 'b', to: 'a', amount: 300 },
      { from: 'c', to: 'a', amount: 300 },
      { from: 'c', to: 'b', amount: 300 },
    ]));
  });
});
