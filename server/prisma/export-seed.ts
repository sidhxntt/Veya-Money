/**
 * Writes the demo account (+91 98765 43210) as it is now to prisma/seed-data.json, so `make seed` /
 * `make reset` bring it back. Change the demo data in the app, then run `make seed-export`.
 */
import 'dotenv/config';
import { writeFileSync } from 'node:fs';
import { prisma } from '../src/lib/db.js';
import type { SeedData } from './seed-types.js';

const phone = process.argv[2] ?? '+919876543210';
const user = await prisma.user.findUniqueOrThrow({ where: { phone } });

const records = await prisma.record.findMany({ where: { userId: user.id, deleted: false, entity: { not: '_seed' } }, orderBy: { seq: 'asc' } });
const mine = await prisma.groupMember.findMany({
  where: { userId: user.id, leftAt: null, group: { deleted: false } },
  include: { group: true },
  orderBy: { group: { createdAt: 'asc' } },
});

const groups: SeedData['groups'] = [];
for (const { group: g } of mine) {
  const [members, expenses, settlements] = await Promise.all([
    prisma.groupMember.findMany({ where: { groupId: g.id }, orderBy: { createdAt: 'asc' } }),
    prisma.expense.findMany({ where: { groupId: g.id, deleted: false }, include: { payers: true, splits: true }, orderBy: [{ spentOn: 'asc' }, { createdAt: 'asc' }] }),
    prisma.settlement.findMany({ where: { groupId: g.id, deleted: false }, orderBy: { createdAt: 'asc' } }),
  ]);
  groups.push({
    id: g.id, name: g.name, colorIndex: g.colorIndex, tripMode: g.tripMode, simplifyDebts: g.simplifyDebts, defaultSplit: g.defaultSplit,
    countInSpending: g.countInSpending, hasKitty: g.hasKitty, budget: g.budget === null ? null : Number(g.budget), extra: g.extra,
    members: members.map((m) => ({
      id: m.id, isMe: m.userId === user.id, name: m.name, phone: m.phone, upi: m.upi, role: m.role, extra: m.extra, left: m.leftAt !== null,
    })),
    expenses: expenses.map((e) => ({
      id: e.id, title: e.title, amount: Number(e.amount), category: e.category, spentOn: e.spentOn, method: e.method, note: e.note,
      items: e.items as unknown[], extra: e.extra,
      payers: e.payers.map((p) => ({ memberId: p.memberId, amount: Number(p.amount) })),
      splits: e.splits.map((s) => ({ memberId: s.memberId, amount: Number(s.amount) })),
    })),
    settlements: settlements.map((s) => ({
      id: s.id, fromMember: s.fromMember, toMember: s.toMember, amount: Number(s.amount), method: s.method, note: s.note, extra: s.extra,
    })),
  });
}

const out: SeedData = {
  user: { phone, name: user.name, upi: user.upi, gender: user.gender, birthYear: user.birthYear },
  // Without the month each bill or EMI was ticked off in (`forMonth`), so "paid" is about the month it's seeded in.
  records: records.map((r) => {
    const { forMonth: _, ...data } = r.data as Record<string, unknown>;
    return { entity: r.entity, id: r.id, data };
  }),
  groups,
};
writeFileSync(new URL('./seed-data.json', import.meta.url), JSON.stringify(out, null, 2) + '\n');
console.log(`Exported ${out.records.length} records and ${out.groups.length} groups to prisma/seed-data.json`);
await prisma.$disconnect();
