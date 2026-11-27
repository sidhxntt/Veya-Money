/**
 * Group maths. Positive net = the group owes this member money (they're owed); negative = they owe.
 * For each expense: payers go up by what they paid, everyone in the split goes down by their share.
 * A settlement from A to B means A paid B: A goes up, B goes down.
 */
export interface Flow { memberId: string; amount: number }
export interface Transfer { from: string; to: string; amount: number }

export function nets(
  memberIds: string[],
  expenses: { payers: Flow[]; splits: Flow[] }[],
  settlements: { from: string; to: string; amount: number }[],
): Map<string, number> {
  const net = new Map<string, number>(memberIds.map((id) => [id, 0]));
  const add = (id: string, v: number) => net.set(id, (net.get(id) ?? 0) + v);
  for (const e of expenses) {
    for (const p of e.payers) add(p.memberId, p.amount);
    for (const s of e.splits) add(s.memberId, -s.amount);
  }
  for (const s of settlements) {
    add(s.from, s.amount);
    add(s.to, -s.amount);
  }
  return net;
}

/** Fewest payments that square everyone up: biggest debtor pays biggest creditor, repeat. */
export function simplify(net: Map<string, number>): Transfer[] {
  const creditors = [...net].filter(([, v]) => v > 0).map(([id, v]) => ({ id, v })).sort((a, b) => b.v - a.v);
  const debtors = [...net].filter(([, v]) => v < 0).map(([id, v]) => ({ id, v: -v })).sort((a, b) => b.v - a.v);
  const out: Transfer[] = [];
  let i = 0; let j = 0;
  while (i < debtors.length && j < creditors.length) {
    const d = debtors[i]!; const c = creditors[j]!;
    const amount = Math.min(d.v, c.v);
    if (amount > 0) out.push({ from: d.id, to: c.id, amount });
    d.v -= amount; c.v -= amount;
    if (d.v === 0) i++;
    if (c.v === 0) j++;
  }
  return out;
}

/** Who owes whom without simplifying: each expense's split owes that expense's payers, pro rata. */
export function pairwise(
  expenses: { payers: Flow[]; splits: Flow[] }[],
  settlements: { from: string; to: string; amount: number }[],
): Transfer[] {
  const owed = new Map<string, number>(); // key "from>to"
  const add = (from: string, to: string, v: number) => {
    if (from === to || v === 0) return;
    owed.set(`${from}>${to}`, (owed.get(`${from}>${to}`) ?? 0) + v);
  };
  for (const e of expenses) {
    const total = e.payers.reduce((s, p) => s + p.amount, 0);
    if (total === 0) continue;
    for (const s of e.splits) {
      // Hand out this share across payers; give rounding leftovers to the last payer.
      let left = s.amount;
      e.payers.forEach((p, k) => {
        const part = k === e.payers.length - 1 ? left : Math.floor((s.amount * p.amount) / total);
        left -= part;
        add(s.memberId, p.memberId, part);
      });
    }
  }
  for (const s of settlements) add(s.to, s.from, s.amount);
  // Net out A>B against B>A.
  const out: Transfer[] = [];
  const seen = new Set<string>();
  for (const [key, v] of owed) {
    const [a, b] = key.split('>') as [string, string];
    if (seen.has(`${b}>${a}`)) continue;
    seen.add(key);
    const back = owed.get(`${b}>${a}`) ?? 0;
    const diff = v - back;
    if (diff > 0) out.push({ from: a, to: b, amount: diff });
    else if (diff < 0) out.push({ from: b, to: a, amount: -diff });
  }
  return out.sort((x, y) => y.amount - x.amount);
}
