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
    for (const s of e.splits) {
      // This share across the payers, the same way the app does it (GE4).
      for (const [payer, part] of apportion(s.amount, e.payers)) add(s.memberId, payer, part);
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

/**
 * One person's share of an expense, owed to its payers in proportion to what each paid (GE4). The app does the same
 * (`AppStore.apportion`), so both sides show the same debts: round each part down, then hand out what is left one
 * unit at a time, biggest remainder first (then whoever paid more, then the payers' order). Whole rupees when every
 * figure is whole rupees, as group amounts are (GE11); paise only for an older row that has them. The parts always
 * add up to the share.
 */
export function apportion(share: number, payers: Flow[]): Map<string, number> {
  const out = new Map<string, number>();
  const total = payers.reduce((s, p) => s + p.amount, 0);
  if (total <= 0 || share === 0) return out;
  const unit = share % 100 === 0 && payers.every((p) => p.amount % 100 === 0) ? 100 : 1;
  const s = BigInt(share / unit);
  const t = BigInt(total / unit);
  const rows = payers.map((p, order) => {
    const exact = s * BigInt(p.amount / unit);
    return { id: p.memberId, part: exact / t, rest: exact % t, paid: p.amount, order };
  });
  let left = s - rows.reduce((sum, r) => sum + r.part, 0n);
  const ranked = [...rows].sort((a, b) => (a.rest !== b.rest ? (b.rest > a.rest ? 1 : -1) : b.paid - a.paid || a.order - b.order));
  for (const r of ranked) {
    if (left <= 0n) break;
    r.part += 1n;
    left -= 1n;
  }
  for (const r of rows) out.set(r.id, (out.get(r.id) ?? 0) + Number(r.part) * unit);
  return out;
}
