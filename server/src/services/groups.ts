import { prisma, type Tx } from '../lib/db.js';
import { forbidden, notFound } from '../lib/errors.js';
import { enqueuePush } from '../lib/queue.js';
import { nets, pairwise, simplify, type Transfer } from './balances.js';

/** The caller's member row in a group; 404 if the group's gone, 403 if they're not in it. */
export async function memberOf(groupId: string, userId: string, db: Tx | typeof prisma = prisma) {
  const group = await db.group.findUnique({ where: { id: groupId } });
  if (!group || group.deleted) throw notFound('Group not found');
  const member = await db.groupMember.findFirst({ where: { groupId, userId, leftAt: null } });
  if (!member) throw forbidden("You're not in this group");
  return { group, member };
}

/** When the owner leaves or deletes their account, the longest-standing member with the app takes over. */
export async function passOwnership(db: Tx, groupId: string, fromMemberId: string) {
  const heir = await db.groupMember.findFirst({
    where: { groupId, leftAt: null, userId: { not: null }, id: { not: fromMemberId } },
    orderBy: { createdAt: 'asc' },
  });
  if (!heir) return;
  await db.$executeRaw`
    UPDATE group_members SET role = 'owner', seq = nextval('group_seq'), updated_at = now() WHERE id = ${heir.id}::uuid`;
}

/** Balances for a group: each member's net, and who should pay whom. */
export async function groupBalances(groupId: string, simplifyDebts: boolean) {
  const [members, expenses, settles] = await Promise.all([
    prisma.groupMember.findMany({ where: { groupId } }),
    prisma.expense.findMany({ where: { groupId, deleted: false }, include: { payers: true, splits: true } }),
    prisma.settlement.findMany({ where: { groupId, deleted: false } }),
  ]);
  const ex = expenses.map((e) => ({
    payers: e.payers.map((p) => ({ memberId: p.memberId, amount: Number(p.amount) })),
    splits: e.splits.map((s) => ({ memberId: s.memberId, amount: Number(s.amount) })),
  }));
  const st = settles.map((s) => ({ from: s.fromMember, to: s.toMember, amount: Number(s.amount) }));
  const net = nets(members.map((m) => m.id), ex, st);
  const debts: Transfer[] = simplifyDebts ? simplify(net) : pairwise(ex, st);
  return {
    members: members.map((m) => ({ memberId: m.id, name: m.name, userId: m.userId, net: net.get(m.id) ?? 0 })),
    debts,
    total: ex.reduce((s, e) => s + e.splits.reduce((a, b) => a + b.amount, 0), 0),
  };
}

/** Records something that happened and pushes it to everyone else in the group who has the app. */
export async function groupEvent(
  db: Tx,
  groupId: string,
  actorId: string,
  kind: string,
  payload: Record<string, unknown>,
  push?: { title: string; body: string },
) {
  await db.groupEvent.create({ data: { groupId, actorId, kind, payload: payload as object } });
  if (!push) return;
  const others = await db.groupMember.findMany({
    where: { groupId, leftAt: null, userId: { not: null, notIn: [actorId] } },
    select: { userId: true },
  });
  await enqueuePush({
    userIds: others.map((o) => o.userId!).filter(Boolean),
    title: push.title,
    body: push.body,
    link: `veyamoney://group/${groupId}`,
    collapseId: `group-${groupId}`,
    topic: 'Groups',
  });
}

/** "₹1,234.50" from paise, Indian grouping. */
export function inr(paise: number): string {
  const rupees = paise / 100;
  return '₹' + rupees.toLocaleString('en-IN', { minimumFractionDigits: paise % 100 ? 2 : 0, maximumFractionDigits: 2 });
}
