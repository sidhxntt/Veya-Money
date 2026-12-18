import { prisma, type Tx } from '../lib/db.js';
import { forbidden, HttpError } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { enqueuePush, enqueuePushes, type PushJob } from '../lib/queue.js';
import { pairwise, simplify, type Transfer } from './balances.js';

/**
 * The caller's member row in a group; 404 if the group's gone, 403 if they're not in it. The 404 has its own code,
 * `group_gone`, so a phone with changes for a group its owner deleted can keep them rather than drop them (GE14).
 */
export async function memberOf(groupId: string, userId: string, db: Tx | typeof prisma = prisma) {
  const group = await db.group.findUnique({ where: { id: groupId } });
  if (!group || group.deleted) throw new HttpError(404, 'group_gone', 'Group not found');
  const member = await db.groupMember.findFirst({ where: { groupId, userId, leftAt: null } });
  if (!member) throw forbidden("You're not in this group");
  return { group, member };
}

/**
 * Takes the group's row lock for the rest of the transaction. Every change to a group starts with it, so two
 * changes to one group run one after the other: balances are never added up from half the picture, a check made
 * before a write still holds when the write lands, and changes reach the feed in the order they were committed.
 */
export async function lockGroup(db: Tx, groupId: string) {
  await db.$queryRaw`SELECT 1 FROM groups WHERE id = ${groupId}::uuid FOR UPDATE`;
}

/**
 * When the owner leaves or deletes their account, the longest-standing member with the app takes over: someone
 * who joined or kept the group before anyone put in without asking who hasn't said yes (GP5).
 */
export async function passOwnership(db: Tx, groupId: string, fromMemberId: string) {
  const heirs = await db.groupMember.findMany({
    where: { groupId, leftAt: null, userId: { not: null }, id: { not: fromMemberId } },
    orderBy: { createdAt: 'asc' },
  });
  const heir = heirs.find((m) => m.addedBy === null || m.acceptedAt !== null) ?? heirs[0];
  if (!heir) return;
  await db.$executeRaw`
    UPDATE group_members SET role = 'owner', seq = nextval('group_seq'), updated_at = now() WHERE id = ${heir.id}::uuid`;
}

/**
 * Balances for a group: each member's net and who should pay whom. Nets and the total are stored (see
 * `recomputeBalances`), so simplified debts need no history; person-to-person debts still read it.
 */
export async function groupBalances(groupId: string, simplifyDebts: boolean) {
  const [members, group] = await Promise.all([
    prisma.groupMember.findMany({ where: { groupId } }),
    prisma.group.findUniqueOrThrow({ where: { id: groupId }, select: { total: true } }),
  ]);
  const net = new Map(members.map((m) => [m.id, Number(m.net)]));
  let debts: Transfer[];
  if (simplifyDebts) {
    debts = simplify(net);
  } else {
    const [expenses, settles] = await Promise.all([
      prisma.expense.findMany({ where: { groupId, deleted: false }, include: { payers: true, splits: true } }),
      prisma.settlement.findMany({ where: { groupId, deleted: false } }),
    ]);
    debts = pairwise(
      expenses.map((e) => ({
        payers: e.payers.map((p) => ({ memberId: p.memberId, amount: Number(p.amount) })),
        splits: e.splits.map((s) => ({ memberId: s.memberId, amount: Number(s.amount) })),
      })),
      settles.map((s) => ({ from: s.fromMember, to: s.toMember, amount: Number(s.amount) })),
    );
  }
  return {
    members: members.map((m) => ({ memberId: m.id, name: m.name, userId: m.userId, net: net.get(m.id) ?? 0 })),
    debts,
    total: Number(group.total),
  };
}

/**
 * Adds up the group's expenses and settle-ups into each member's stored `net` and the group's `total`.
 * Run in the same transaction as every change to them, so reading a balance never re-adds the history.
 * A settle-up from A to B means A paid B: A goes up, B goes down.
 */
export async function recomputeBalances(db: Tx, groupId: string) {
  await db.$executeRaw`
    WITH flows AS (
      SELECT p.member_id, p.amount AS v FROM expense_payers p JOIN expenses e ON e.id = p.expense_id
        WHERE e.group_id = ${groupId}::uuid AND NOT e.deleted
      UNION ALL SELECT s.member_id, -s.amount FROM expense_splits s JOIN expenses e ON e.id = s.expense_id
        WHERE e.group_id = ${groupId}::uuid AND NOT e.deleted
      UNION ALL SELECT from_member, amount FROM settlements WHERE group_id = ${groupId}::uuid AND NOT deleted
      UNION ALL SELECT to_member, -amount FROM settlements WHERE group_id = ${groupId}::uuid AND NOT deleted
    ), nets AS (SELECT member_id, SUM(v) AS net FROM flows GROUP BY member_id)
    UPDATE group_members m SET net = COALESCE(n.net, 0)
    FROM group_members g LEFT JOIN nets n ON n.member_id = g.id
    WHERE g.group_id = ${groupId}::uuid AND m.id = g.id`;
  await db.$executeRaw`
    UPDATE groups SET total = COALESCE((
      SELECT SUM(s.amount) FROM expense_splits s JOIN expenses e ON e.id = s.expense_id
      WHERE e.group_id = ${groupId}::uuid AND NOT e.deleted), 0)
    WHERE id = ${groupId}::uuid`;
}

/** Pushes waiting for their transaction to commit (see `groupTransaction`). */
const outbox = new WeakMap<object, PushJob[]>();

/**
 * A transaction for group changes. Pushes its events queue are sent only after it commits, so the
 * transaction never waits on Redis and nobody hears about a change that was rolled back.
 */
export async function groupTransaction<T>(run: (tx: Tx) => Promise<T>, options?: { timeout?: number }): Promise<T> {
  const jobs: PushJob[] = [];
  const result = await prisma.$transaction(async (tx) => {
    outbox.set(tx, jobs);
    return run(tx);
  }, options);
  // The change is saved. A push that can't be queued (Redis down) must not turn it into an error the app retries.
  try {
    await enqueuePushes(jobs);
  } catch (err) {
    logger.warn({ err, count: jobs.length }, 'pushes not queued');
  }
  return result;
}

/** Records something that happened and pushes it to everyone else in the group who has the app. */
export async function groupEvent(
  db: Tx,
  groupId: string,
  actorId: string,
  kind: string,
  payload: Record<string, unknown>,
  push?: { title: string; body: string; collapse?: string },
) {
  // The actor's name in the group as it was then (GE15), so the history still says who a year on.
  const actor = await db.groupMember.findFirst({ where: { groupId, userId: actorId }, orderBy: { createdAt: 'desc' }, select: { name: true } });
  await db.groupEvent.create({ data: { groupId, actorId, actorName: actor?.name ?? null, kind, payload: payload as object } });
  if (!push) return;
  // Someone put in without asking who hasn't kept the group hears only that they were added, not everything
  // after it (GP5): they decide from the group itself.
  const others = await db.groupMember.findMany({
    where: {
      groupId, leftAt: null, userId: { not: null, notIn: [actorId] },
      ...(kind === 'group.created' ? {} : { OR: [{ addedBy: null }, { acceptedAt: { not: null } }] }),
    },
    select: { userId: true },
  });
  const job: PushJob = {
    userIds: others.map((o) => o.userId!).filter(Boolean),
    title: push.title,
    body: push.body,
    link: `veyamoney://group/${groupId}`,
    collapseId: push.collapse ?? `group-${groupId}`,
    topic: 'Groups',
    groupId,
  };
  const waiting = outbox.get(db);
  if (waiting) waiting.push(job);
  else await enqueuePush(job);
}

/** A push to particular people (someone removed from a group), sent once the transaction commits. */
export function notify(db: Tx, job: PushJob) {
  const waiting = outbox.get(db);
  if (waiting) waiting.push(job);
}

/** "₹1,234.50" from paise, Indian grouping. */
export function inr(paise: number): string {
  const rupees = paise / 100;
  return '₹' + rupees.toLocaleString('en-IN', { minimumFractionDigits: paise % 100 ? 2 : 0, maximumFractionDigits: 2 });
}
