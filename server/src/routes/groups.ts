import { randomInt, randomUUID } from 'node:crypto';
import { Router } from 'express';
import { z } from 'zod';
import { prisma, type Tx } from '../lib/db.js';
import { badRequest, conflict, forbidden, notFound, unavailable } from '../lib/errors.js';
import { config } from '../config.js';
import { logger } from '../lib/logger.js';
import { deleteKeys } from '../lib/s3.js';
import { body, day, paise, pastDay, query, uuid } from '../lib/validate.js';
import { UPI_PATTERN } from './upi.js';
import { me } from '../middleware/auth.js';
import { inviteLimiter } from '../middleware/rateLimit.js';
import { groupBalances, groupEvent, groupTransaction, inr, lockGroup, memberOf, notify, passOwnership, recomputeBalances } from '../services/groups.js';
import { inviteUrl } from './links.js';

export const groupsRouter = Router();

type Table = 'groups' | 'group_members' | 'expenses' | 'settlements';
/** Moves a row to the end of the group change feed. */
const bump = (db: Tx | typeof prisma, table: Table, id: string) =>
  db.$executeRawUnsafe(`UPDATE ${table} SET seq = nextval('group_seq'), updated_at = now() WHERE id = $1::uuid`, id);

const memberShape = (m: {
  id: string; name: string; userId: string | null; phone: string | null; upi: string | null; role: string; extra: unknown; leftAt: Date | null;
  contactChangedBy?: string | null; contactChangedAt?: Date | null; upiSetBy?: string | null; upiSetAt?: Date | null;
}) => ({
  id: m.id, name: m.name, userId: m.userId, phone: m.phone, upi: m.upi, role: m.role, extra: m.extra, leftAt: m.leftAt, hasApp: m.userId !== null,
  /** Someone else changed this place's UPI ID or phone number: who (a member id) and when, shown before paying (GP6). */
  contactChangedBy: m.contactChangedBy ?? null, contactChangedAt: m.contactChangedAt ?? null,
  // Whose phone the UPI ID came from, and when (UP5): settle up shows it beside the ID.
  upiSetBy: m.upi ? m.upiSetBy ?? null : null, upiSetAt: m.upi ? m.upiSetAt ?? null : null,
});

/** Put into the group by someone else (no invite opened) and not kept yet: they can still walk away (GP5). */
const unanswered = (m: { addedBy: string | null; acceptedAt: Date | null }) => m.addedBy !== null && m.acceptedAt === null;
/** The same as a query: rows that joined by themselves, or were added and kept. */
const answered = { OR: [{ addedBy: null }, { acceptedAt: { not: null } }] };

/** Who set a UPI ID and when, for a row being written: nothing when there's no ID. */
const upiSource = (upi: string | null | undefined, by: string) => (upi ? { upiSetBy: by, upiSetAt: new Date() } : { upiSetBy: null, upiSetAt: null });

/**
 * Money in a group is whole rupees (GE11): the app works in rupees, so a paisa here could never be shown or settled,
 * and an expense's parts would stop adding up on the phone. Every group amount is refused unless it is whole.
 */
const groupPaise = paise.refine((v) => v % 100 === 0, 'Amounts in a group are whole rupees');

/** Details only the app reads. Kept small so nobody can park megabytes in a group. */
const extra = z.record(z.string(), z.unknown()).refine((v) => JSON.stringify(v).length <= 20_000, 'Too much extra data');
/** Payment method as the app shows it: UPI, Cash, Card, Bank, or an app name like GPay. */
const method = z.string().trim().max(30).nullable().optional();
/**
 * Plain members, guests (one-off, outside your contacts) and the group kitty. The server sets the
 * other two roles: `owner`, and `deleted` for someone who deleted their account (kept for the balances).
 */
const memberRole = z.enum(['member', 'guest', 'kitty']).default('member');
/** A phone number or UPI ID typed for someone else: any format (people type them loosely), but never long. */
const contact = z.string().trim().max(100);
/** A phone number typed for someone: digits with the usual spaces, dashes, brackets and a leading +; 7 to 15 digits. */
const phoneField = contact.refine((v) => v === '' || (/^\+?[\d\s\-()]+$/.test(v) && (v.match(/\d/g)?.length ?? 0) >= 7 && (v.match(/\d/g)?.length ?? 0) <= 15),
  'Enter a phone number like 98765 43210');
/** A UPI ID typed for someone: checked as your own is on your profile (GP11). Empty clears it. */
const upiField = contact.refine((v) => v === '' || UPI_PATTERN.test(v), 'Enter a UPI ID like name@okhdfc');
/** A person's name in a group: no control characters or line breaks, and something to read once trimmed (GP11). */
const memberName = z.string().trim().min(1).max(60)
  .refine((v) => !/[\p{Cc}\u2028\u2029]/u.test(v), 'A name can\'t have line breaks or hidden characters')
  .refine((v) => /[\p{L}\p{N}]/u.test(v), 'A name needs a letter or a number');
/** The most people one group holds: the same number an expense can name. */
const MAX_MEMBERS = 100;
const memberInput = z.object({
  id: uuid, name: memberName, phone: phoneField.optional(), upi: upiField.optional(),
  role: memberRole, extra: extra.default({}),
  /** Someone with the app you've shared a group with: they're in straight away, without the invite link. */
  userId: uuid.optional(),
});
type MemberInput = z.infer<typeof memberInput>;

/**
 * Of these accounts, the ones that are, or once were, in a group with you (even one since left or deleted), and
 * haven't blocked you (GP5: someone who blocked you is told the same as a stranger, so the block isn't given away).
 */
const known = async (userId: string, others: string[]) => {
  const rows = others.length ? await prisma.groupMember.findMany({
    where: { userId: { in: others }, group: { members: { some: { userId } } }, user: { blocks: { none: { blockedId: userId } } } },
    distinct: ['userId'],
    select: { user: { select: { id: true, name: true, phone: true, upi: true } } },
  }) : [];
  return new Map(rows.flatMap((r) => (r.user ? [[r.user.id, r.user] as const] : [])));
};

/**
 * The new rows for these members. One naming an account joins as that account, with its own name and UPI ID. Only
 * someone you've shared a group with can be added that way: anyone else has to open the invite link themselves.
 */
async function memberRows(groupId: string, userId: string, members: MemberInput[]) {
  const accounts = members.flatMap((m) => (m.userId ? [m.userId] : []));
  if (accounts.includes(userId) || new Set(accounts).size !== accounts.length) throw badRequest('Someone is in the list twice');
  const people = await known(userId, accounts);
  return members.map((m) => {
    const user = m.userId ? people.get(m.userId) : undefined;
    if (m.userId && !user) throw forbidden(`Send ${m.name} the invite link: you haven't shared a group yet`);
    const upi = user ? user.upi : m.upi || null;
    return {
      id: m.id, groupId, extra: m.extra as object,
      userId: user?.id ?? null, name: user?.name || m.name, phone: user ? user.phone : m.phone || null, upi,
      role: user ? 'member' : m.role,
      // Put in without opening an invite: theirs to keep or leave (GP5).
      addedBy: user ? userId : null,
      // Someone with the app brings their own; anyone else's was typed on the phone of the person adding them.
      ...upiSource(upi, user?.id ?? userId),
    };
  });
}

const expenseInclude = { payers: true, splits: true } as const;
type ExpenseRow = Awaited<ReturnType<typeof prisma.expense.findFirstOrThrow<{ where: { id: string }; include: typeof expenseInclude }>>>;
const expenseShape = (e: ExpenseRow) => ({
  id: e.id, groupId: e.groupId, title: e.title, amount: Number(e.amount), category: e.category, spentOn: e.spentOn,
  method: e.method, note: e.note, items: e.items, extra: e.extra, receiptKey: e.receiptKey, createdBy: e.createdBy,
  /** Who added it, by their name in the group then (GE15): still there after they leave or delete their account. */
  createdByName: e.createdByName, deleted: e.deleted,
  version: e.version, createdAt: e.createdAt, updatedAt: e.updatedAt,
  payers: e.payers.map((p) => ({ memberId: p.memberId, amount: Number(p.amount) })),
  splits: e.splits.map((s) => ({ memberId: s.memberId, amount: Number(s.amount) })),
});

const settings = {
  name: z.string().trim().min(1).max(60),
  colorIndex: z.number().int().min(0).max(50),
  tripMode: z.boolean(),
  simplifyDebts: z.boolean(),
  defaultSplit: z.string().max(30),
  countInSpending: z.boolean(),
  hasKitty: z.boolean(),
  budget: groupPaise.nullable(),
  extra,
};

// ---------------------------------------------------------------- groups

groupsRouter.get('/', async (req, res) => {
  const userId = me(req);
  // One query: your net and each group's total are stored (recomputeBalances), not re-added here.
  const mine = await prisma.groupMember.findMany({
    where: { userId, leftAt: null, group: { deleted: false } },
    include: { group: { include: { _count: { select: { members: { where: { leftAt: null } } } } } } },
    orderBy: { group: { updatedAt: 'desc' } },
  });
  // Groups someone put you in without an invite, not kept yet: who did, by their name in that group (GP5).
  const waiting = mine.filter(unanswered);
  const adders = waiting.length ? await prisma.groupMember.findMany({
    where: { OR: waiting.map((m) => ({ groupId: m.groupId, userId: m.addedBy! })) },
    select: { groupId: true, userId: true, name: true },
  }) : [];
  const groups = mine.map((m) => {
    const by = unanswered(m) ? adders.find((a) => a.groupId === m.groupId && a.userId === m.addedBy) : undefined;
    return {
      id: m.group.id, name: m.group.name, colorIndex: m.group.colorIndex, tripMode: m.group.tripMode,
      memberCount: m.group._count.members, myMemberId: m.id, myNet: Number(m.net),
      total: Number(m.group.total), updatedAt: m.group.updatedAt,
      /** Put in by someone else and not kept yet: keep it (POST /:id/keep) or leave, whatever it says you owe. */
      addedBy: unanswered(m) ? { userId: m.addedBy, name: by?.name ?? 'Someone' } : null,
    };
  });
  res.json({ groups });
});

/** How long a deleted group or expense can be brought back. */
const RESTORE_DAYS = 30;
const restoreSince = () => new Date(Date.now() - RESTORE_DAYS * 24 * 3600_000);
/** How the app ties the second half of a "paid on behalf" to the first: its note is `pair:<first id>`. */
const PAIR = 'pair:';

/** Groups you made and deleted in the last 30 days, which you can restore (R5). */
groupsRouter.get('/deleted', async (req, res) => {
  const rows = await prisma.groupMember.findMany({
    where: { userId: me(req), role: 'owner', leftAt: null, group: { deleted: true, updatedAt: { gte: restoreSince() } } },
    include: { group: true },
    orderBy: { group: { updatedAt: 'desc' } },
  });
  res.json({ groups: rows.map((m) => ({ id: m.group.id, name: m.group.name, total: Number(m.group.total), deletedAt: m.group.updatedAt })) });
});

/**
 * Deletes for good every group you made and deleted: they leave Recently deleted and can't be brought back. Only
 * groups already deleted, and only yours; everyone else stopped seeing them when you deleted them.
 */
groupsRouter.delete('/deleted', async (req, res) => {
  const rows = await prisma.groupMember.findMany({
    where: { userId: me(req), role: 'owner', leftAt: null, group: { deleted: true } },
    select: { groupId: true },
  });
  const ids = rows.map((r) => r.groupId);
  if (ids.length > 0) {
    // Their receipt photos go too: "for good" covers the files, not only the rows.
    const receipts = await prisma.expense.findMany({ where: { groupId: { in: ids }, receiptKey: { not: null }, group: { deleted: true } }, select: { receiptKey: true } });
    await prisma.group.deleteMany({ where: { id: { in: ids }, deleted: true } });
    await deleteKeys(receipts.flatMap((r) => (r.receiptKey ? [r.receiptKey] : []))).catch((err) => logger.warn({ err }, 'receipts of deleted groups not removed'));
  }
  res.json({ removed: ids.length });
});

/** Brings back a group its owner deleted in the last 30 days, with everything in it, for everyone in it. */
groupsRouter.post('/:groupId/restore', async (req, res) => {
  const userId = me(req);
  const groupId = req.params.groupId!;
  const group = await prisma.group.findUnique({ where: { id: groupId } });
  if (!group) throw notFound('Group not found');
  const member = await prisma.groupMember.findFirst({ where: { groupId, userId, leftAt: null } });
  if (!member) throw forbidden("You're not in this group");
  if (group.deleted) {
    if (member.role !== 'owner') throw forbidden('Only the person who made the group can bring it back');
    if (group.updatedAt < restoreSince()) throw notFound(`Deleted groups can be brought back for ${RESTORE_DAYS} days`);
    await groupTransaction(async (tx) => {
      await lockGroup(tx, groupId);
      await tx.group.update({ where: { id: groupId }, data: { deleted: false } });
      await bump(tx, 'groups', groupId);
      await groupEvent(tx, groupId, userId, 'group.restored', { name: group.name },
        { title: group.name, body: `${member.name} brought back ${group.name}` });
    });
  }
  res.json(await groupDetail(groupId, userId));
});

groupsRouter.post('/', async (req, res) => {
  const userId = me(req);
  const input = body(req, z.object({
    id: uuid,
    /** Your own member row's id (client-made, so the phone can reference it offline). */
    myMemberId: uuid,
    ...settings,
    colorIndex: settings.colorIndex.default(0),
    tripMode: settings.tripMode.default(false),
    simplifyDebts: settings.simplifyDebts.default(true),
    defaultSplit: settings.defaultSplit.default('equal'),
    countInSpending: settings.countInSpending.default(true),
    hasKitty: settings.hasKitty.default(false),
    budget: settings.budget.optional(),
    extra: extra.default({}),
    /** App-owned details for your own member row. */
    myExtra: extra.default({}),
    members: z.array(memberInput).max(MAX_MEMBERS - 1).default([]),
    /**
     * A group brought in from elsewhere (a Splitwise export, SW1) comes with its history: every expense and
     * settle-up goes in with the group, in one transaction, so a few hundred rows on mobile data can't land half-way.
     */
    expenses: z.array(expenseInput.extend({ id: uuid })).max(MAX_IMPORT).default([]),
    settlements: z.array(settlementInput).max(MAX_IMPORT).default([]),
  }));

  const existing = await prisma.group.findUnique({ where: { id: input.id } });
  if (existing) {
    // Same create sent twice: return what's there if it's yours, and which of the entries sent with it it holds.
    await memberOf(input.id, userId);
    return res.status(200).json({ ...await groupDetail(input.id, userId), imported: await importedIds(input.id, input) });
  }

  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId } });
  const rows = await memberRows(input.id, userId, input.members);
  await checkImport(input.myMemberId, input.members.map((m) => m.id), input.expenses, input.settlements, userId);
  await groupTransaction(async (tx) => {
    await tx.group.create({
      data: {
        id: input.id, name: input.name, colorIndex: input.colorIndex, tripMode: input.tripMode, simplifyDebts: input.simplifyDebts,
        defaultSplit: input.defaultSplit, countInSpending: input.countInSpending, hasKitty: input.hasKitty,
        budget: input.budget ?? null, extra: input.extra as object, createdBy: userId,
      },
    });
    await tx.groupMember.create({
      data: { id: input.myMemberId, groupId: input.id, userId, name: user.name || 'Someone', phone: user.phone, upi: user.upi, role: 'owner', extra: input.myExtra as object, ...upiSource(user.upi, userId) },
    });
    for (const data of rows) await tx.groupMember.create({ data });
    if (input.expenses.length > 0 || input.settlements.length > 0) await importHistory(tx, input.id, userId, input.expenses, input.settlements);
    // Anyone added straight away hears about it (once, not once per imported row).
    await groupEvent(tx, input.id, userId, 'group.created',
      { name: input.name, ...(input.expenses.length || input.settlements.length ? { imported: { expenses: input.expenses.length, settlements: input.settlements.length } } : {}) },
      { title: input.name, body: `${user.name || 'Someone'} added you to the group` });
  }, { timeout: 30_000 });
  const imported = { expenses: input.expenses.map((e) => e.id), settlements: input.settlements.map((s) => s.id) };
  res.status(201).json({ ...await groupDetail(input.id, userId), imported });
});

// ---------------------------------------------------------------- a group's history, brought in with it (SW1)

/** The most expenses, and settle-ups, one new group can bring in with it. */
const MAX_IMPORT = 5_000;
type ImportedExpense = z.infer<typeof expenseInput> & { id: string };
type ImportedSettlement = z.infer<typeof settlementInput>;

/**
 * Checks the whole history before anything is written: each expense's payers and split add up and only name people
 * in the new group, settle-ups are between two of them, and no id is in use already. One bad row turns the request
 * down with its title, and the phone sends the group alone and the rows one by one.
 */
async function checkImport(myMemberId: string, memberIds: string[], expenses: ImportedExpense[], settlements: ImportedSettlement[], userId: string) {
  if (expenses.length === 0 && settlements.length === 0) return;
  const people = new Set([myMemberId, ...memberIds]);
  const sum = (f: { amount: number }[]) => f.reduce((s, x) => s + x.amount, 0);
  for (const e of expenses) {
    if (sum(e.payers) !== e.amount) throw badRequest(`${e.title}: who paid adds up to ${inr(sum(e.payers))}, not ${inr(e.amount)}`);
    if (sum(e.splits) !== e.amount) throw badRequest(`${e.title}: the split adds up to ${inr(sum(e.splits))}, not ${inr(e.amount)}`);
    if ([...e.payers, ...e.splits].some((f) => !people.has(f.memberId))) throw badRequest(`${e.title}: someone in it is not in the group`);
    if (new Set(e.payers.map((p) => p.memberId)).size !== e.payers.length) throw badRequest(`${e.title}: someone is listed twice in who paid`);
    if (new Set(e.splits.map((p) => p.memberId)).size !== e.splits.length) throw badRequest(`${e.title}: someone is listed twice in the split`);
    checkReceipt(e.receiptKey, userId);
  }
  for (const s of settlements) {
    if (s.fromMember === s.toMember) throw badRequest("Can't settle with yourself");
    if (!people.has(s.fromMember) || !people.has(s.toMember)) throw badRequest('Both people must be in the group');
  }
  const expenseIds = expenses.map((e) => e.id);
  const settlementIds = settlements.map((s) => s.id);
  if (new Set(expenseIds).size !== expenseIds.length || new Set(settlementIds).size !== settlementIds.length) throw badRequest('An entry is in the list twice');
  const [takenExpenses, takenSettlements] = await Promise.all([
    expenseIds.length ? prisma.expense.count({ where: { id: { in: expenseIds } } }) : 0,
    settlementIds.length ? prisma.settlement.count({ where: { id: { in: settlementIds } } }) : 0,
  ]);
  if (takenExpenses + takenSettlements > 0) throw conflict('An entry with that id is already saved');
}

/** Writes the history in a few statements (not one per row), then adds up the balances once. */
async function importHistory(tx: Tx, groupId: string, userId: string, expenses: ImportedExpense[], settlements: ImportedSettlement[]) {
  const chunk = <T>(rows: T[], size = 1_000) => Array.from({ length: Math.ceil(rows.length / size) }, (_, i) => rows.slice(i * size, (i + 1) * size));
  for (const part of chunk(expenses)) {
    await tx.expense.createMany({
      data: part.map((e) => ({
        id: e.id, groupId, title: e.title, amount: e.amount, category: e.category, spentOn: e.spentOn, method: e.method ?? null,
        note: e.note, items: e.items as object[], extra: e.extra as object, receiptKey: e.receiptKey ?? null, createdBy: userId,
      })),
    });
  }
  for (const part of chunk(expenses.flatMap((e) => e.payers.map((p) => ({ expenseId: e.id, memberId: p.memberId, amount: p.amount }))))) {
    await tx.expensePayer.createMany({ data: part });
  }
  for (const part of chunk(expenses.flatMap((e) => e.splits.map((p) => ({ expenseId: e.id, memberId: p.memberId, amount: p.amount }))))) {
    await tx.expenseSplit.createMany({ data: part });
  }
  for (const part of chunk(settlements)) {
    await tx.settlement.createMany({
      data: part.map((s) => ({
        id: s.id, groupId, fromMember: s.fromMember, toMember: s.toMember, amount: s.amount, method: s.method ?? null,
        note: s.note, extra: s.extra as object, createdBy: userId,
      })),
    });
  }
  await recomputeBalances(tx, groupId);
}

/** Of the entries sent with a group, the ones it holds (a create sent again after the first went through). */
async function importedIds(groupId: string, input: { expenses: { id: string }[]; settlements: { id: string }[] }) {
  const [expenses, settlements] = await Promise.all([
    input.expenses.length ? prisma.expense.findMany({ where: { groupId, id: { in: input.expenses.map((e) => e.id) } }, select: { id: true } }) : [],
    input.settlements.length ? prisma.settlement.findMany({ where: { groupId, id: { in: input.settlements.map((s) => s.id) } }, select: { id: true } }) : [],
  ]);
  return { expenses: expenses.map((e) => e.id), settlements: settlements.map((s) => s.id) };
}

async function groupDetail(groupId: string, userId: string) {
  const { group, member } = await memberOf(groupId, userId);
  const [members, balances] = await Promise.all([
    prisma.groupMember.findMany({ where: { groupId }, orderBy: { createdAt: 'asc' } }),
    groupBalances(groupId, group.simplifyDebts),
  ]);
  return {
    group: {
      id: group.id, name: group.name, colorIndex: group.colorIndex, tripMode: group.tripMode, simplifyDebts: group.simplifyDebts,
      defaultSplit: group.defaultSplit, countInSpending: group.countInSpending, hasKitty: group.hasKitty,
      budget: group.budget === null ? null : Number(group.budget), extra: group.extra, createdBy: group.createdBy, createdAt: group.createdAt, updatedAt: group.updatedAt,
      version: group.version,
    },
    myMemberId: member.id,
    members: members.map(memberShape),
    balances,
  };
}

groupsRouter.get('/:groupId', async (req, res) => {
  res.json(await groupDetail(req.params.groupId!, me(req)));
});

groupsRouter.patch('/:groupId', async (req, res) => {
  const userId = me(req);
  const groupId = req.params.groupId!;
  await memberOf(groupId, userId);
  const { baseVersion, ...input } = body(req, z.object(settings).partial().extend({
    /** SY7: the version the phone last saw. If someone changed the settings since, a conflict holds the server's copy. */
    baseVersion: z.number().int().min(1).optional(),
  }));
  await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    // Under the lock, so two changes sent together can't both pass the check.
    if (baseVersion !== undefined) {
      const now = await tx.group.findUniqueOrThrow({ where: { id: groupId } });
      if (now.version !== baseVersion) throw conflict("Someone else changed this group's settings", { server: groupRow(now) });
    }
    await tx.group.update({ where: { id: groupId }, data: { ...input, extra: input.extra as object | undefined, version: { increment: 1 } } });
    await bump(tx, 'groups', groupId);
    await groupEvent(tx, groupId, userId, 'group.updated', input);
  });
  res.json(await groupDetail(groupId, userId));
});

groupsRouter.delete('/:groupId', async (req, res) => {
  const userId = me(req);
  const groupId = req.params.groupId!;
  const { group, member } = await memberOf(groupId, userId);
  if (member.role !== 'owner') throw forbidden('Only the person who made the group can delete it');
  await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    await tx.group.update({ where: { id: groupId }, data: { deleted: true } });
    await bump(tx, 'groups', groupId);
    await groupEvent(tx, groupId, userId, 'group.deleted', { name: group.name },
      { title: group.name, body: `${member.name} deleted ${group.name}` });
  });
  res.json({ deleted: true });
});

// ---------------------------------------------------------------- members

groupsRouter.post('/:groupId/members', async (req, res) => {
  const userId = me(req);
  const groupId = req.params.groupId!;
  const { group } = await memberOf(groupId, userId);
  const input = body(req, memberInput);
  // Sent twice, or they opened the invite link in the meantime: the row they already have.
  const existing = await prisma.groupMember.findUnique({ where: { id: input.id } })
    ?? (input.userId ? await prisma.groupMember.findFirst({ where: { groupId, userId: input.userId, leftAt: null } }) : null);
  if (existing && existing.groupId !== groupId) throw conflict('That member id belongs to another group');
  if (!existing) {
    const [data] = await memberRows(groupId, userId, [input]);
    await groupTransaction(async (tx) => {
      await lockGroup(tx, groupId);
      if (await tx.groupMember.count({ where: { groupId, leftAt: null } }) >= MAX_MEMBERS) {
        throw badRequest(`A group can have up to ${MAX_MEMBERS} people`);
      }
      await tx.groupMember.create({ data: data! });
      await groupEvent(tx, groupId, userId, 'member.added', { memberId: input.id, name: data!.name },
        { title: group.name, body: `${data!.name} was added` });
      // Someone with the app put in straight away hears it from the one who did, and that it's theirs to keep (GP5).
      if (data!.userId) {
        const actor = await tx.groupMember.findFirst({ where: { groupId, userId, leftAt: null }, select: { name: true } });
        notify(tx, {
          userIds: [data!.userId], title: group.name, body: `${actor?.name ?? 'Someone'} added you to ${group.name}. Open it to keep it or leave.`,
          link: `veyamoney://group/${groupId}`, collapseId: `group-${groupId}`, topic: 'Groups', groupId,
        });
      }
    });
  }
  const id = existing?.id ?? input.id;
  res.status(existing ? 200 : 201).json({ member: memberShape(await prisma.groupMember.findUniqueOrThrow({ where: { id } })) });
});

groupsRouter.patch('/:groupId/members/:memberId', async (req, res) => {
  const userId = me(req);
  const { groupId, memberId } = req.params as { groupId: string; memberId: string };
  const { group, member: actor } = await memberOf(groupId, userId);
  const input = body(req, z.object({
    name: memberName, phone: phoneField.nullable(), upi: upiField.nullable(), extra,
    /** `member` makes a one-off guest a full member of the group. Nothing else changes a role here. */
    role: z.enum(['member', 'guest', 'kitty']),
  }).partial());
  const target = await prisma.groupMember.findFirst({ where: { id: memberId, groupId } });
  if (!target) throw notFound('Member not found');
  // An account never goes onto a row here: a place in a group is joined from that group's own invite, nowhere else.
  const role = input.role;
  const details = { name: input.name, phone: input.phone === '' ? null : input.phone, upi: input.upi === '' ? null : input.upi, extra: input.extra };
  if (target.userId && target.userId !== userId) throw forbidden('People with the app edit their own details');
  // Settle-ups pay to these, so on someone else's row only the owner can change them. Sending the same value is fine.
  if (target.userId !== userId && actor.role !== 'owner') {
    const differs = (next: string | null | undefined, now: string | null) => next !== undefined && (next || null) !== (now || null);
    if (differs(input.upi, target.upi) || differs(input.phone, target.phone)) {
      throw forbidden("Only the group's owner can change someone's UPI ID or phone number");
    }
  }
  const promote = role === 'member' && target.role === 'guest';
  const changed = (next: string | null | undefined, now: string | null) => next !== undefined && (next || null) !== (now || null);
  const payTo = target.userId !== userId && (changed(input.upi, target.upi) || changed(input.phone, target.phone));
  // What the row held before someone joined as it stays with the row (see unclaim), whatever the app sends.
  const before = (target.extra as Record<string, unknown> | null)?.[BEFORE_JOIN];
  const extraNow = details.extra === undefined ? undefined
    : { ...(details.extra as Record<string, unknown>), ...(before === undefined ? {} : { [BEFORE_JOIN]: before }) };
  const member = await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    const row = await tx.groupMember.update({
      where: { id: memberId },
      data: {
        ...details, extra: extraNow as object | undefined, ...(promote ? { role: 'member' } : {}),
        // Shown beside the UPI ID before anyone pays it: "changed by Asha on 12 Dec" (GP6).
        ...(payTo ? { contactChangedBy: actor.id, contactChangedAt: new Date() } : {}),
        ...(changed(input.upi, target.upi) ? upiSource(input.upi, userId) : {}),
      },
    });
    await bump(tx, 'group_members', memberId);
    // Settle-ups pay to these: everyone hears when they change on someone else's row, and it stays in the history.
    if (payTo) {
      const what = changed(input.upi, target.upi) ? 'UPI ID' : 'phone number';
      await groupEvent(tx, groupId, userId, 'member.contact_changed', { memberId, name: row.name, what },
        { title: group.name, body: `${actor.name} changed ${row.name}'s ${what}` });
    }
    return row;
  });
  res.json({ member: memberShape(member) });
});

/**
 * Undoes a join: the account comes off the row, which goes back to "not joined yet" with its name, expenses and
 * balance as they were. For when an invite reached the wrong person. Only the group's owner can, and not to themselves.
 */
groupsRouter.post('/:groupId/members/:memberId/unclaim', async (req, res) => {
  const userId = me(req);
  const { groupId, memberId } = req.params as { groupId: string; memberId: string };
  const { group, member: actor } = await memberOf(groupId, userId);
  if (actor.role !== 'owner') throw forbidden("Only the group's owner can undo a join");
  const target = await prisma.groupMember.findFirst({ where: { id: memberId, groupId, leftAt: null } });
  if (!target) throw notFound('Member not found');
  if (target.id === actor.id || target.role === 'owner') throw badRequest("You can't undo your own place in the group");
  if (!target.userId) return res.json({ member: memberShape(target), changed: false });
  const member = await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    // Joining wrote the joiner's own name, phone number and UPI ID onto the row. They go back to what the row
    // held before, so a settle-up for this place never pays the person who joined by mistake.
    const { [BEFORE_JOIN]: before, ...rest } = (target.extra ?? {}) as Record<string, unknown>;
    const was = before as { name?: string; phone?: string | null; upi?: string | null; upiSetBy?: string | null; upiSetAt?: string | null } | undefined;
    const row = await tx.groupMember.update({
      where: { id: memberId },
      data: {
        userId: null, extra: rest as object, addedBy: null, acceptedAt: null, contactChangedBy: null, contactChangedAt: null,
        ...(was ? { name: was.name || target.name, phone: was.phone ?? null, upi: was.upi ?? null } : { phone: null, upi: null }),
        upiSetBy: was?.upi ? was.upiSetBy ?? null : null,
        upiSetAt: was?.upi && was.upiSetAt ? new Date(was.upiSetAt) : null,
      },
    });
    await bump(tx, 'group_members', memberId);
    // The link they joined with still works for anyone holding it: end the group's own links.
    await tx.invite.deleteMany({ where: { groupId, memberId: null } });
    await groupEvent(tx, groupId, userId, 'member.unclaimed', { memberId, name: row.name });
    notify(tx, {
      userIds: [target.userId!], title: group.name, body: `${actor.name} took you out of ${group.name}`,
      collapseId: `removed-${groupId}`, topic: 'Groups',
    });
    return row;
  });
  res.json({ member: memberShape(member), changed: true });
});

/**
 * Removes someone (or yourself, via /leave). Their balance has to be settled first.
 * - The owner can remove anyone else. When the owner leaves, the longest-standing member with the app takes over.
 * - Anyone can remove people without the app: guests, the kitty, people who haven't joined yet.
 * - Someone with the app is removed only by the owner, or leaves themselves.
 * - Someone put in without an invite who never kept the group can leave whatever it says they owe (GP5): with a
 *   balance, their account comes off the place, which stays with its name and balance for the others to sort out.
 */
async function removeMember(groupId: string, memberId: string, actorId: string, leaving = false) {
  const { group, member: actor } = await memberOf(groupId, actorId);
  const target = await prisma.groupMember.findFirst({ where: { id: memberId, groupId, leftAt: null } });
  if (!target) throw notFound('Member not found');
  if (target.id === actor.id) {
    if (!leaving && actor.role === 'owner') throw badRequest('To leave the group, use Leave group');
  } else if (target.role === 'owner') {
    throw forbidden("You can't remove the person who made the group");
  } else if (actor.role !== 'owner' && target.userId !== null) {
    throw forbidden("Only the group's owner can remove someone who has the app");
  }
  await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    // Read under the lock: an expense that landed a moment ago counts.
    const now = await tx.groupMember.findFirst({ where: { id: memberId, groupId, leftAt: null } });
    if (!now) return;
    const net = Number(now.net);
    if (net !== 0 && leaving && target.id === actor.id && unanswered(now)) {
      await tx.groupMember.update({
        where: { id: memberId },
        data: {
          userId: null, phone: null, upi: null, addedBy: null, acceptedAt: null, contactChangedBy: null, contactChangedAt: null,
          ...(now.role === 'owner' ? { role: 'member' } : {}),
        },
      });
      await bump(tx, 'group_members', memberId);
      if (now.role === 'owner') await passOwnership(tx, groupId, memberId);
      await groupEvent(tx, groupId, actorId, 'member.declined', { memberId, name: now.name, net },
        { title: group.name, body: `${now.name} left ${group.name}: they never agreed to be in it. Their place stays, with its balance.` });
      return;
    }
    if (net !== 0) throw conflict(`Settle up first: ${net > 0 ? 'they are owed' : 'they owe'} ${inr(Math.abs(net))}`, { net });
    await tx.groupMember.update({ where: { id: memberId }, data: { leftAt: new Date() } });
    await bump(tx, 'group_members', memberId);
    if (target.role === 'owner') await passOwnership(tx, groupId, memberId);
    await groupEvent(tx, groupId, actorId, 'member.left', { memberId, name: target.name });
    // Someone with the app who was taken out by another person: the group's link stops working for them, and they are told.
    if (target.userId && target.id !== actor.id) {
      await tx.invite.deleteMany({ where: { groupId, memberId: null } });
      notify(tx, {
        userIds: [target.userId], title: group.name, body: `${actor.name} removed you from ${group.name}`,
        collapseId: `removed-${groupId}`, topic: 'Groups',
      });
    }
  });
}

groupsRouter.delete('/:groupId/members/:memberId', async (req, res) => {
  const { groupId, memberId } = req.params as { groupId: string; memberId: string };
  await removeMember(groupId, memberId, me(req));
  res.json({ removed: true });
});

groupsRouter.post('/:groupId/leave', async (req, res) => {
  const userId = me(req);
  const groupId = req.params.groupId!;
  const { member } = await memberOf(groupId, userId);
  /** `block`: also block whoever put you in (only for a group you never kept). */
  const { block } = body(req, z.object({ block: z.boolean().default(false) }).default({ block: false }));
  const adder = unanswered(member) ? member.addedBy : null;
  await removeMember(groupId, member.id, userId, true);
  if (block && adder && adder !== userId) {
    await prisma.block.upsert({ where: { userId_blockedId: { userId, blockedId: adder } }, create: { userId, blockedId: adder }, update: {} });
  }
  res.json({ left: true, blocked: Boolean(block && adder) });
});

/** Keeps a group someone put you in: from then on it's like any group you joined (GP5). */
groupsRouter.post('/:groupId/keep', async (req, res) => {
  const { member } = await memberOf(req.params.groupId!, me(req));
  if (unanswered(member)) await prisma.groupMember.update({ where: { id: member.id }, data: { acceptedAt: new Date() } });
  res.json({ kept: true });
});

/** Adding an expense or a settle-up yourself is keeping the group. */
const keepOnUse = async (db: Tx, member: { id: string; addedBy: string | null; acceptedAt: Date | null }) => {
  if (unanswered(member)) await db.groupMember.update({ where: { id: member.id }, data: { acceptedAt: new Date() } });
};

// ---------------------------------------------------------------- expenses

const flows = z.array(z.object({ memberId: uuid, amount: groupPaise })).min(1).max(100);
const expenseInput = z.object({
  title: z.string().trim().min(1).max(120),
  amount: groupPaise.refine((v) => v > 0, 'Amount must be more than ₹0'),
  category: z.string().max(30).default('other'),
  spentOn: pastDay,
  method,
  note: z.string().max(500).default(''),
  items: z.array(z.unknown()).max(200).refine((v) => JSON.stringify(v).length <= 100_000, 'Too many item details').default([]),
  extra: extra.default({}),
  receiptKey: z.string().max(300).nullable().optional(),
  payers: flows,
  splits: flows,
});

/**
 * Payers and splits must each add up to the amount, and only use current members of the group.
 * When editing, people already on the expense still count even if they've left since.
 */
async function checkFlows(groupId: string, e: z.infer<typeof expenseInput>, alreadyOn: string[] = []) {
  const sum = (f: { amount: number }[]) => f.reduce((s, x) => s + x.amount, 0);
  if (sum(e.payers) !== e.amount) throw badRequest(`Who paid adds up to ${inr(sum(e.payers))}, not ${inr(e.amount)}`);
  if (sum(e.splits) !== e.amount) throw badRequest(`The split adds up to ${inr(sum(e.splits))}, not ${inr(e.amount)}`);
  const ids = [...new Set([...e.payers, ...e.splits].map((f) => f.memberId))];
  const found = await prisma.groupMember.count({
    where: { groupId, id: { in: ids }, OR: [{ leftAt: null }, { id: { in: alreadyOn } }] },
  });
  if (found !== ids.length) throw badRequest('Someone in this expense is not in the group');
  if (new Set(e.payers.map((p) => p.memberId)).size !== e.payers.length) throw badRequest('Someone is listed twice in who paid');
  if (new Set(e.splits.map((p) => p.memberId)).size !== e.splits.length) throw badRequest('Someone is listed twice in the split');
}

/**
 * A receipt on an expense must be one you uploaded (under `receipts/<your id>/`), or the one
 * already on it when editing. Otherwise anyone could attach, and then view, someone else's file.
 */
function checkReceipt(key: string | null | undefined, userId: string, current: string | null = null) {
  if (!key || key === current || key.startsWith(`receipts/${userId}/`)) return;
  throw badRequest("That receipt wasn't uploaded by you. Add the photo again.");
}

groupsRouter.get('/:groupId/expenses', async (req, res) => {
  const groupId = req.params.groupId!;
  await memberOf(groupId, me(req));
  const { limit, before } = query(req, z.object({
    limit: z.coerce.number().int().min(1).max(200).default(50),
    /** Pass the last page's oldest spentOn to page back. */
    before: day.optional(),
  }));
  const rows = await prisma.expense.findMany({
    where: { groupId, deleted: false, ...(before ? { spentOn: { lt: before } } : {}) },
    include: expenseInclude,
    orderBy: [{ spentOn: 'desc' }, { createdAt: 'desc' }],
    take: limit,
  });
  res.json({ expenses: rows.map(expenseShape) });
});

groupsRouter.post('/:groupId/expenses', async (req, res) => {
  const userId = me(req);
  const groupId = req.params.groupId!;
  const { group, member } = await memberOf(groupId, userId);
  const input = body(req, expenseInput.extend({ id: uuid }));

  const existing = await prisma.expense.findUnique({ where: { id: input.id }, include: expenseInclude });
  if (existing) {
    if (existing.groupId !== groupId) throw conflict('That expense id belongs to another group');
    return res.status(200).json({ expense: expenseShape(existing) });
  }
  checkReceipt(input.receiptKey, userId);
  await checkFlows(groupId, input);

  await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    await tx.expense.create({
      data: {
        id: input.id, groupId, title: input.title, amount: input.amount, category: input.category, spentOn: input.spentOn,
        method: input.method ?? null, note: input.note, items: input.items as object[], extra: input.extra as object, receiptKey: input.receiptKey ?? null, createdBy: userId,
        createdByName: member.name,
        payers: { create: input.payers.map((p) => ({ memberId: p.memberId, amount: p.amount })) },
        splits: { create: input.splits.map((s) => ({ memberId: s.memberId, amount: s.amount })) },
      },
    });
    await tx.group.update({ where: { id: groupId }, data: { updatedAt: new Date() } });
    await recomputeBalances(tx, groupId);
    await keepOnUse(tx, member);
    await groupEvent(tx, groupId, userId, 'expense.added', { expenseId: input.id, title: input.title, amount: input.amount },
      { title: group.name, body: `${member.name} added ${input.title} · ${inr(input.amount)}` });
  });
  const created = await prisma.expense.findUniqueOrThrow({ where: { id: input.id }, include: expenseInclude });
  res.status(201).json({ expense: expenseShape(created) });
});

groupsRouter.patch('/:groupId/expenses/:expenseId', async (req, res) => {
  const userId = me(req);
  const { groupId, expenseId } = req.params as { groupId: string; expenseId: string };
  const { group, member } = await memberOf(groupId, userId);
  const input = body(req, expenseInput.extend({ baseVersion: z.number().int().min(1).optional() }));
  const current = await prisma.expense.findFirst({ where: { id: expenseId, groupId }, include: expenseInclude });
  if (!current || current.deleted) throw notFound('Expense not found');
  if (input.baseVersion !== undefined && input.baseVersion !== current.version) {
    throw conflict('Someone else changed this expense', { server: expenseShape(current) });
  }
  checkReceipt(input.receiptKey, userId, current.receiptKey);
  await checkFlows(groupId, input, [...current.payers, ...current.splits].map((f) => f.memberId));

  await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    // Under the lock, so two edits sent together can't both pass the check.
    const fresh = await tx.expense.findUniqueOrThrow({ where: { id: expenseId }, include: expenseInclude });
    if (fresh.deleted) throw notFound('Expense not found');
    if (input.baseVersion !== undefined && input.baseVersion !== fresh.version) {
      throw conflict('Someone else changed this expense', { server: expenseShape(fresh) });
    }
    await tx.expensePayer.deleteMany({ where: { expenseId } });
    await tx.expenseSplit.deleteMany({ where: { expenseId } });
    await tx.expense.update({
      where: { id: expenseId },
      data: {
        title: input.title, amount: input.amount, category: input.category, spentOn: input.spentOn, method: input.method ?? null,
        note: input.note, items: input.items as object[], extra: input.extra as object, receiptKey: input.receiptKey ?? null, version: { increment: 1 },
        payers: { create: input.payers.map((p) => ({ memberId: p.memberId, amount: p.amount })) },
        splits: { create: input.splits.map((s) => ({ memberId: s.memberId, amount: s.amount })) },
      },
    });
    await bump(tx, 'expenses', expenseId);
    await recomputeBalances(tx, groupId);
    await groupEvent(tx, groupId, userId, 'expense.edited', { expenseId, title: input.title, amount: input.amount },
      { title: group.name, body: `${member.name} edited ${input.title}` });
  });
  const updated = await prisma.expense.findUniqueOrThrow({ where: { id: expenseId }, include: expenseInclude });
  res.json({ expense: expenseShape(updated) });
});

groupsRouter.delete('/:groupId/expenses/:expenseId', async (req, res) => {
  const userId = me(req);
  const { groupId, expenseId } = req.params as { groupId: string; expenseId: string };
  const { group, member } = await memberOf(groupId, userId);
  const current = await prisma.expense.findFirst({ where: { id: expenseId, groupId } });
  if (!current) throw notFound('Expense not found');
  if (!current.deleted) {
    await groupTransaction(async (tx) => {
      await lockGroup(tx, groupId);
      await tx.expense.update({ where: { id: expenseId }, data: { deleted: true, version: { increment: 1 } } });
      await bump(tx, 'expenses', expenseId);
      await recomputeBalances(tx, groupId);
      await groupEvent(tx, groupId, userId, 'expense.deleted', { expenseId, title: current.title },
        { title: group.name, body: `${member.name} deleted ${current.title}` });
    });
  }
  res.json({ deleted: true });
});

/**
 * Expenses and settle-ups deleted from the group in the last 30 days, newest first, which anyone in it can restore
 * (R5; settle-ups GE8). The half of a "paid on behalf" pair is left out: restoring the other brings both back.
 */
groupsRouter.get('/:groupId/deleted', async (req, res) => {
  const groupId = req.params.groupId!;
  await memberOf(groupId, me(req));
  const [rows, settles] = await Promise.all([
    prisma.expense.findMany({
      where: { groupId, deleted: true, updatedAt: { gte: restoreSince() } }, orderBy: { updatedAt: 'desc' }, take: 100,
    }),
    prisma.settlement.findMany({
      where: { groupId, deleted: true, updatedAt: { gte: restoreSince() }, NOT: { note: { startsWith: PAIR } } },
      include: { from: { select: { name: true } }, to: { select: { name: true } } },
      orderBy: { updatedAt: 'desc' }, take: 100,
    }),
  ]);
  res.json({
    expenses: rows.map((e) => ({ id: e.id, title: e.title, amount: Number(e.amount), spentOn: e.spentOn, deletedAt: e.updatedAt })),
    settlements: settles.map((s) => ({ id: s.id, from: s.from.name, to: s.to.name, amount: Number(s.amount), deletedAt: s.updatedAt })),
  });
});

/** Brings a deleted expense back as it was, splits and all, and puts balances back. */
groupsRouter.post('/:groupId/expenses/:expenseId/restore', async (req, res) => {
  const userId = me(req);
  const { groupId, expenseId } = req.params as { groupId: string; expenseId: string };
  const { group, member } = await memberOf(groupId, userId);
  const current = await prisma.expense.findFirst({ where: { id: expenseId, groupId } });
  if (!current) throw notFound('Expense not found');
  if (current.deleted) {
    if (current.updatedAt < restoreSince()) throw notFound(`Deleted expenses can be brought back for ${RESTORE_DAYS} days`);
    await groupTransaction(async (tx) => {
      await lockGroup(tx, groupId);
      await tx.expense.update({ where: { id: expenseId }, data: { deleted: false, version: { increment: 1 } } });
      await bump(tx, 'expenses', expenseId);
      await recomputeBalances(tx, groupId);
      await groupEvent(tx, groupId, userId, 'expense.restored', { expenseId, title: current.title, amount: Number(current.amount) },
        { title: group.name, body: `${member.name} brought back ${current.title}` });
    });
  }
  const restored = await prisma.expense.findUniqueOrThrow({ where: { id: expenseId }, include: expenseInclude });
  res.json({ expense: expenseShape(restored) });
});

// ---------------------------------------------------------------- settlements

const settlementInput = z.object({
  id: uuid, fromMember: uuid, toMember: uuid,
  amount: groupPaise.refine((v) => v > 0, 'Amount must be more than ₹0'),
  method,
  note: z.string().max(300).default(''),
  extra: extra.default({}),
});
type SettlementInput = z.infer<typeof settlementInput>;
const settlementShape = <T extends { amount: bigint }>(s: T) => ({ ...s, amount: Number(s.amount) });

groupsRouter.post('/:groupId/settlements', async (req, res) => {
  const userId = me(req);
  const groupId = req.params.groupId!;
  const { group, member } = await memberOf(groupId, userId);
  const input = body(req, settlementInput.extend({
    /**
     * "Paid on behalf" is two settle-ups that only mean something together (GE9): the debtor pays the creditor, and
     * owes the person who really paid. The second comes in the same request, and both are saved or neither.
     */
    pair: settlementInput.optional(),
  }));
  const { pair, ...first } = input;
  const all: SettlementInput[] = pair ? [first, pair] : [first];
  if (all.some((x) => x.fromMember === x.toMember)) throw badRequest("Can't settle with yourself");
  if (pair && pair.id === first.id) throw badRequest('The two halves of a payment need their own ids');
  const existing = await prisma.settlement.findUnique({ where: { id: first.id } });
  if (existing) {
    if (existing.groupId !== groupId) throw conflict('That settlement id belongs to another group');
    const second = pair ? await prisma.settlement.findUnique({ where: { id: pair.id } }) : null;
    return res.status(200).json({ settlement: settlementShape(existing), ...(second ? { pair: settlementShape(second) } : {}) });
  }
  if (pair && await prisma.settlement.findUnique({ where: { id: pair.id } })) throw conflict('That settlement id is already used');
  // Someone who has left can still be settled with while the group shows a balance for them (an old expense was
  // edited, or a settle-up removed, after they left): otherwise that balance could never be cleared.
  const ids = [...new Set(all.flatMap((x) => [x.fromMember, x.toMember]))];
  const people = await prisma.groupMember.findMany({
    where: { groupId, id: { in: ids }, OR: [{ leftAt: null }, { net: { not: 0 } }] },
  });
  if (people.length !== ids.length) throw badRequest('Both people must be in the group');
  const person = (id: string) => people.find((p) => p.id === id)!;

  const [settlement, second] = await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    const made = [];
    for (const [k, x] of all.entries()) {
      const from = person(x.fromMember); const to = person(x.toMember);
      const s = await tx.settlement.create({
        data: {
          id: x.id, groupId, fromMember: x.fromMember, toMember: x.toMember, amount: x.amount,
          method: x.method ?? null, note: x.note, extra: x.extra as object, createdBy: userId, createdByName: member.name,
        },
      });
      // The pair's second half is the same payment seen from the other side: one push says it.
      await groupEvent(tx, groupId, userId, 'settlement.added', { settlementId: s.id, from: from.name, to: to.name, amount: x.amount },
        // Its own slot on the lock screen: a later "edited Chai" in the same group doesn't replace it.
        k > 0 ? undefined : { title: group.name, body: `${from.name} paid ${to.name} ${inr(x.amount)}${member.id === from.id || member.id === to.id ? '' : ` (added by ${member.name})`}`, collapse: `settle-${s.id}` });
      made.push(s);
    }
    await tx.group.update({ where: { id: groupId }, data: { updatedAt: new Date() } });
    await recomputeBalances(tx, groupId);
    await keepOnUse(tx, member);
    return made;
  });
  res.status(201).json({ settlement: settlementShape(settlement!), ...(second ? { pair: settlementShape(second) } : {}) });
});

/**
 * A settle-up's app-owned details changed: today only "confirmed by bank" (the payer's phone saw the bank SMS for
 * it). Who paid whom and how much can't change; that's a delete and a new one.
 */
groupsRouter.patch('/:groupId/settlements/:settlementId', async (req, res) => {
  const userId = me(req);
  const { groupId, settlementId } = req.params as { groupId: string; settlementId: string };
  const { member } = await memberOf(groupId, userId);
  const input = body(req, z.object({ extra }));
  const s = await prisma.settlement.findFirst({ where: { id: settlementId, groupId, deleted: false } });
  if (!s) throw notFound('Settlement not found');
  // "Confirmed by bank" means a bank SMS for this payment was seen: only the two people it is between can say so.
  const was = s.extra as Record<string, unknown>;
  const next = input.extra as Record<string, unknown>;
  if (next.bankConfirmed === true && was.bankConfirmed !== true && member.id !== s.fromMember && member.id !== s.toMember) {
    throw forbidden('Only the person who paid, or the one who was paid, can confirm a settle-up');
  }
  const merged = { ...was, ...next };
  if (JSON.stringify(merged).length > 20_000) throw badRequest('Too much extra data');
  const updated = await groupTransaction(async (tx) => {
    await lockGroup(tx, groupId);
    const row = await tx.settlement.update({ where: { id: settlementId }, data: { extra: merged as object } });
    await bump(tx, 'settlements', settlementId);
    await tx.group.update({ where: { id: groupId }, data: { updatedAt: new Date() } });
    await groupEvent(tx, groupId, userId, 'settlement.updated', { settlementId });
    return row;
  });
  res.json({ settlement: { ...updated, amount: Number(updated.amount) } });
});

groupsRouter.delete('/:groupId/settlements/:settlementId', async (req, res) => {
  const userId = me(req);
  const { groupId, settlementId } = req.params as { groupId: string; settlementId: string };
  const { group, member } = await memberOf(groupId, userId);
  const s = await prisma.settlement.findFirst({ where: { id: settlementId, groupId } });
  if (!s) throw notFound('Settlement not found');
  if (!s.deleted) {
    const pair = await prisma.groupMember.findMany({ where: { id: { in: [s.fromMember, s.toMember] } }, select: { id: true, name: true } });
    const name = (id: string) => pair.find((p) => p.id === id)?.name ?? 'Someone';
    await groupTransaction(async (tx) => {
      await lockGroup(tx, groupId);
      await tx.settlement.update({ where: { id: settlementId }, data: { deleted: true } });
      await bump(tx, 'settlements', settlementId);
      await recomputeBalances(tx, groupId);
      // Balances change for the two people it was between, so nobody finds out by accident.
      await groupEvent(tx, groupId, userId, 'settlement.deleted',
        { settlementId, from: name(s.fromMember), to: name(s.toMember), amount: Number(s.amount) },
        { title: group.name, body: `${member.name} removed a settle-up: ${name(s.fromMember)} paid ${name(s.toMember)} ${inr(Number(s.amount))}`, collapse: `settle-${settlementId}` });
    });
  }
  res.json({ deleted: true });
});

/**
 * Brings back a settle-up deleted in the last 30 days (GE8), with the other half of a "paid on behalf" pair, and puts
 * balances back.
 */
groupsRouter.post('/:groupId/settlements/:settlementId/restore', async (req, res) => {
  const userId = me(req);
  const { groupId, settlementId } = req.params as { groupId: string; settlementId: string };
  const { group, member } = await memberOf(groupId, userId);
  const s = await prisma.settlement.findFirst({ where: { id: settlementId, groupId }, include: { from: true, to: true } });
  if (!s) throw notFound('Settlement not found');
  if (s.deleted) {
    if (s.updatedAt < restoreSince()) throw notFound(`Deleted settle-ups can be brought back for ${RESTORE_DAYS} days`);
    const partnerId = s.note.startsWith(PAIR) ? s.note.slice(PAIR.length) : null;
    const halves = await prisma.settlement.findMany({
      where: { groupId, deleted: true, id: { not: s.id }, OR: [{ note: `${PAIR}${s.id}` }, ...(partnerId ? [{ id: partnerId }] : [])] },
      select: { id: true },
    });
    await groupTransaction(async (tx) => {
      await lockGroup(tx, groupId);
      for (const id of [s.id, ...halves.map((h) => h.id)]) {
        await tx.settlement.update({ where: { id }, data: { deleted: false } });
        await bump(tx, 'settlements', id);
      }
      await recomputeBalances(tx, groupId);
      await groupEvent(tx, groupId, userId, 'settlement.restored',
        { settlementId: s.id, from: s.from.name, to: s.to.name, amount: Number(s.amount) },
        { title: group.name, body: `${member.name} brought back a settle-up: ${s.from.name} paid ${s.to.name} ${inr(Number(s.amount))}`, collapse: `settle-${s.id}` });
    });
  }
  res.json({ settlement: settlementShape(await prisma.settlement.findUniqueOrThrow({ where: { id: settlementId } })) });
});

// ---------------------------------------------------------------- balances, changes, activity

groupsRouter.get('/:groupId/balances', async (req, res) => {
  const { group } = await memberOf(req.params.groupId!, me(req));
  res.json(await groupBalances(group.id, group.simplifyDebts));
});

/**
 * Everything in the group that changed after `since` (0 = everything): the group itself, members,
 * expenses (deleted ones flagged) and settlements. Keep the returned cursor for next time.
 */
groupsRouter.get('/:groupId/changes', async (req, res) => {
  const groupId = req.params.groupId!;
  const { group } = await memberOf(groupId, me(req));
  const { since, limit } = query(req, z.object({ since: z.coerce.number().int().min(0).default(0), limit: pageLimit.optional() }));
  res.json(await groupChanges(group, since, limit));
});

/** At most this many expenses and settle-ups in one reply, when the app asks for pages (GE12). */
const pageLimit = z.coerce.number().int().min(1).max(2000);

/**
 * The same for several groups in one request (the app sends each group's cursor): `{ groups: { id: changes } }`.
 * Groups you're not in (any more) are left out.
 */
groupsRouter.post('/changes', async (req, res) => {
  const { since, limit } = body(req, z.object({
    since: z.record(uuid, z.number().int().min(0)).refine((v) => Object.keys(v).length <= 200),
    /** Pages: each group's reply holds at most this many expenses and settle-ups, and says `more` (GE12). */
    limit: pageLimit.optional(),
  }));
  const mine = await prisma.groupMember.findMany({
    where: { userId: me(req), leftAt: null, groupId: { in: Object.keys(since) }, group: { deleted: false } },
    include: { group: true },
  });
  const out: Record<string, unknown> = {};
  await Promise.all(mine.map(async (m) => { out[m.groupId] = await groupChanges(m.group, since[m.groupId] ?? 0, limit); }));
  res.json({ groups: out, gone: await gone(me(req), Object.keys(since).filter((id) => !out[id])) });
});

/**
 * SY8: groups the phone asked about that you're no longer in, and why, so the app can say so: `deleted` (the group
 * is gone), `removed` (someone took you out) or `left` (you left, maybe on another phone). Only groups you were in.
 */
async function gone(userId: string, ids: string[]) {
  const out: Record<string, { name: string; reason: 'deleted' | 'removed' | 'left' }> = {};
  if (ids.length === 0) return out;
  const rows = await prisma.groupMember.findMany({
    where: { userId, groupId: { in: ids } },
    include: { group: { select: { name: true, deleted: true } } },
    orderBy: { createdAt: 'desc' },
  });
  // Your latest place in each (you may have left and joined again).
  const byGroup = new Map<string, (typeof rows)[number]>();
  for (const r of rows) if (!byGroup.has(r.groupId)) byGroup.set(r.groupId, r);
  const latest = [...byGroup.values()];
  const left = latest.filter((r) => !r.group.deleted && r.leftAt);
  const events = left.length === 0 ? [] : await prisma.groupEvent.findMany({
    where: { groupId: { in: left.map((r) => r.groupId) }, kind: 'member.left' },
    orderBy: { createdAt: 'desc' },
  });
  for (const r of latest) {
    if (r.group.deleted) { out[r.groupId] = { name: r.group.name, reason: 'deleted' }; continue; }
    if (!r.leftAt) continue;
    const event = events.find((e) => e.groupId === r.groupId && (e.payload as { memberId?: string })?.memberId === r.id);
    out[r.groupId] = { name: r.group.name, reason: event?.actorId === userId ? 'left' : 'removed' };
  }
  return out;
}

/** The group's own row as the change feed sends it (and a settings conflict, SY7). */
const groupRow = (group: Awaited<ReturnType<typeof memberOf>>['group']) => ({
  id: group.id, name: group.name, colorIndex: group.colorIndex, tripMode: group.tripMode, simplifyDebts: group.simplifyDebts,
  defaultSplit: group.defaultSplit, countInSpending: group.countInSpending, hasKitty: group.hasKitty,
  budget: group.budget === null ? null : Number(group.budget), extra: group.extra, deleted: group.deleted, version: group.version,
});

/**
 * Without `limit`, everything at once (older apps). With it, a page: every changed member (a group holds at most
 * 100), and the first `limit` changed expenses and settle-ups in feed order; `more` says there's another page, from
 * the returned cursor. A group's history from three years back comes down in pieces, never in one reply (GE12).
 */
async function groupChanges(group: Awaited<ReturnType<typeof memberOf>>['group'], since: number, limit?: number) {
  const groupId = group.id;
  const after = { gt: BigInt(since) };
  const page: { orderBy?: { seq: 'asc' }; take?: number } = limit === undefined ? {} : { orderBy: { seq: 'asc' }, take: limit + 1 };
  const [members, allExpenses, allSettles] = await Promise.all([
    prisma.groupMember.findMany({ where: { groupId, seq: after } }),
    prisma.expense.findMany({ where: { groupId, seq: after }, include: expenseInclude, ...page }),
    prisma.settlement.findMany({ where: { groupId, seq: after }, ...page }),
  ]);
  let expenses = allExpenses, settles = allSettles, more = false, last: number | undefined;
  if (limit !== undefined) {
    // The first `limit` of the two, by their place in the feed: anything after the last one waits for the next page.
    const order = [...allExpenses.map((e) => Number(e.seq)), ...allSettles.map((x) => Number(x.seq))].sort((a, b) => a - b);
    more = order.length > limit;
    if (more) {
      last = order[limit - 1]!;
      expenses = allExpenses.filter((e) => Number(e.seq) <= last!);
      settles = allSettles.filter((x) => Number(x.seq) <= last!);
    }
  }
  const seqs = [group.seq, ...members.map((m) => m.seq), ...expenses.map((e) => e.seq), ...settles.map((s) => s.seq)].map(Number);
  return {
    group: Number(group.seq) > since ? groupRow(group) : null,
    members: members.map(memberShape),
    expenses: expenses.map(expenseShape),
    settlements: settles.map((s) => ({ id: s.id, fromMember: s.fromMember, toMember: s.toMember, amount: Number(s.amount), method: s.method, note: s.note, extra: s.extra, deleted: s.deleted, createdAt: s.createdAt, createdByName: s.createdByName })),
    // With more to come, the cursor stops at the page's last expense or settle-up; members and the group row past it
    // come again with the next page, which does no harm.
    cursor: last ?? Math.max(since, ...seqs),
    ...(limit === undefined ? {} : { more }),
  };
}

groupsRouter.get('/:groupId/activity', async (req, res) => {
  const groupId = req.params.groupId!;
  await memberOf(groupId, me(req));
  const { limit, expenseId } = query(req, z.object({
    limit: z.coerce.number().int().min(1).max(100).default(30),
    /** One expense's history: added, edited, deleted, brought back (R6). */
    expenseId: uuid.optional(),
  }));
  const events = await prisma.groupEvent.findMany({
    where: { groupId, ...(expenseId ? { payload: { path: ['expenseId'], equals: expenseId } } : {}) },
    orderBy: { createdAt: 'desc' }, take: limit,
  });
  // Who did it, by their name in this group (the app shows the list as it is: older apps ignore the extra field).
  const actors = [...new Set(events.map((e) => e.actorId).filter((id): id is string => !!id))];
  const members = await prisma.groupMember.findMany({ where: { groupId, userId: { in: actors } }, select: { userId: true, id: true, name: true } });
  const byUser = new Map(members.map((m) => [m.userId, m]));
  // The name kept with the event (GE15) for someone who has since deleted their account.
  res.json({ events: events.map((e) => ({ ...e, actorMemberId: byUser.get(e.actorId ?? '')?.id ?? null, actorName: byUser.get(e.actorId ?? '')?.name ?? e.actorName ?? null })) });
});

// ---------------------------------------------------------------- people

export const peopleRouter = Router();

/**
 * Everyone with the app who is, or ever was, in a group with you: the app's People list, and who it suggests for a new
 * group. Names only. A UPI ID is for settling up, so it comes with a group you're both in.
 */
peopleRouter.get('/', async (req, res) => {
  const userId = me(req);
  const rows = await prisma.groupMember.findMany({
    where: { userId: { not: null }, NOT: { userId }, group: { members: { some: { userId } } } },
    distinct: ['userId'],
    select: { user: { select: { id: true, name: true } } },
  });
  const people = rows.flatMap((r) => (r.user ? [{ userId: r.user.id, name: r.user.name || 'Someone' }] : []));
  res.json({ people: people.sort((a, b) => a.name.localeCompare(b.name) || a.userId.localeCompare(b.userId)) });
});

/** The account named in the path, or a 400. */
const personId = (params: { userId: string }) => {
  const parsed = uuid.safeParse(params.userId);
  if (!parsed.success) throw badRequest('That person was not found');
  return parsed.data;
};

/** People you've blocked: they can't put you into a group (GP5). */
peopleRouter.get('/blocked', async (req, res) => {
  const rows = await prisma.block.findMany({
    where: { userId: me(req) }, orderBy: { createdAt: 'desc' },
    select: { blockedId: true, createdAt: true, blocked: { select: { name: true } } },
  });
  res.json({ people: rows.map((r) => ({ userId: r.blockedId, name: r.blocked.name || 'Someone', blockedAt: r.createdAt })) });
});

/** Blocks someone you've shared a group with. Groups you're both in stay as they are. */
peopleRouter.put('/:userId/block', async (req, res) => {
  const userId = me(req);
  const other = personId(req.params as { userId: string });
  if (other === userId) throw badRequest("You can't block yourself");
  const shared = await prisma.groupMember.findFirst({ where: { userId: other, group: { members: { some: { userId } } } }, select: { id: true } });
  if (!shared) throw notFound("That's not someone you've shared a group with");
  await prisma.block.upsert({ where: { userId_blockedId: { userId, blockedId: other } }, create: { userId, blockedId: other }, update: {} });
  res.json({ blocked: true });
});

peopleRouter.delete('/:userId/block', async (req, res) => {
  const other = personId(req.params as { userId: string });
  await prisma.block.deleteMany({ where: { userId: me(req), blockedId: other } });
  res.json({ blocked: false });
});

// ---------------------------------------------------------------- invites

const INVITE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
/** 8 characters from a crypto-strong source, so codes can't be guessed from earlier ones. */
export const inviteCode = () => Array.from({ length: 8 }, () => INVITE_ALPHABET[randomInt(INVITE_ALPHABET.length)]).join('');

const INVITE_DAYS = 14;
const inviteExpiry = () => new Date(Date.now() + INVITE_DAYS * 24 * 3600_000);
// `url` is the one to share (opens the app, or a web page without it); null until APP_LINK_DOMAIN is set.
const inviteShape = (invite: { code: string; expiresAt: Date; memberId: string | null }) => ({
  code: invite.code, link: `veyamoney://invite/${invite.code}`, url: inviteUrl(invite.code), expiresAt: invite.expiresAt, memberId: invite.memberId,
});

/**
 * An invite link. With no body it is the group's own: anyone holding it can join, until it expires. With `memberId`
 * it is personal, for one person added by name who hasn't joined: it works once, for them, and making a new one
 * for the same person ends the one before.
 */
groupsRouter.post('/:groupId/invites', async (req, res) => {
  if (!config.FEATURE_INVITES) throw unavailable('Invites are paused for a moment. Try again later.');
  const userId = me(req);
  const groupId = req.params.groupId!;
  await memberOf(groupId, userId);
  const { memberId } = body(req, z.object({ memberId: uuid.optional() }).default({}));
  if (memberId) {
    const target = await prisma.groupMember.findFirst({ where: { id: memberId, groupId, leftAt: null } });
    if (!target || UNCLAIMABLE.includes(target.role)) throw notFound('That person is not in this group');
    if (target.userId) throw conflict(`${target.name} has already joined`);
    await prisma.invite.deleteMany({ where: { memberId } });
  }
  const invite = await prisma.invite.create({
    data: { code: inviteCode(), groupId, memberId: memberId ?? null, createdBy: userId, expiresAt: inviteExpiry() },
  });
  res.status(201).json(inviteShape(invite));
});

/** Ends every link to the group that anyone could join with, at once, and makes a new one. Personal links stay. */
groupsRouter.post('/:groupId/invites/reset', async (req, res) => {
  if (!config.FEATURE_INVITES) throw unavailable('Invites are paused for a moment. Try again later.');
  const userId = me(req);
  const groupId = req.params.groupId!;
  await memberOf(groupId, userId);
  const invite = await prisma.$transaction(async (tx) => {
    await tx.invite.deleteMany({ where: { groupId, memberId: null } });
    return tx.invite.create({ data: { code: inviteCode(), groupId, memberId: null, createdBy: userId, expiresAt: inviteExpiry() } });
  });
  res.status(201).json(inviteShape(invite));
});

/**
 * Whether a link made earlier still works: the app asks before sharing one again (GP12). A group's link stops when
 * it expires or someone resets it; a personal one also once its person has joined or left.
 */
groupsRouter.get('/:groupId/invites/:code', async (req, res) => {
  const { groupId, code } = req.params as { groupId: string; code: string };
  await memberOf(groupId, me(req));
  const invite = await prisma.invite.findUnique({ where: { code: code.toUpperCase() } });
  let live = Boolean(invite && invite.groupId === groupId && invite.expiresAt > new Date());
  if (live && invite!.memberId) {
    const target = await prisma.groupMember.findFirst({ where: { id: invite!.memberId, groupId, leftAt: null }, select: { userId: true } });
    live = Boolean(target && target.userId === null);
  }
  res.json({ live, expiresAt: live ? invite!.expiresAt : null });
});

export const invitesRouter = Router();

/** Member rows nobody can join as: the group's pot, and people who deleted their account. */
const UNCLAIMABLE = ['kitty', 'deleted'];
/** Where a row keeps the name, phone number and UPI ID it had before someone joined as it (in its `extra`). */
const BEFORE_JOIN = '_beforeJoin';

/**
 * What tells one place from another of the same name, without giving its details away: the phone's last two digits,
 * the start and bank of a UPI ID, or when it was added.
 */
export function sameNameHint(m: { phone: string | null; upi: string | null; createdAt: Date }) {
  const digits = (m.phone ?? '').replace(/\D/g, '');
  if (digits.length >= 4) return `phone ending ${digits.slice(-2)}`;
  const upi = (m.upi ?? '').split('@');
  if (upi.length === 2 && upi[0]!.length >= 2) return `UPI ${upi[0]!.slice(0, 2)}\u2026@${upi[1]}`;
  return `added ${m.createdAt.toLocaleDateString('en-IN', { day: 'numeric', month: 'short', timeZone: 'Asia/Kolkata' })}`;
}

async function liveInvite(code: string) {
  const invite = await prisma.invite.findUnique({ where: { code: code.toUpperCase() }, include: { group: true } });
  if (!invite || invite.group.deleted) throw notFound('This invite link is not valid');
  if (invite.expiresAt < new Date()) throw notFound('This invite has expired. Ask for a new one.');
  return invite;
}

/** What the invite is for, and which unclaimed member you might be. */
invitesRouter.get('/:code', inviteLimiter, async (req, res) => {
  const invite = await liveInvite((req.params as { code: string }).code);
  const members = await prisma.groupMember.findMany({ where: { groupId: invite.groupId, leftAt: null, role: { notIn: UNCLAIMABLE } } });
  const alreadyMember = members.some((m) => m.userId === me(req));
  // A personal invite names the one person it is for. Once they've joined it is spent.
  const meant = invite.memberId ? members.find((m) => m.id === invite.memberId) : undefined;
  if (invite.memberId && !alreadyMember) {
    if (!meant) throw notFound('This invite is no longer valid. Ask for a new one.');
    if (meant.userId) throw notFound('This invite has already been used. Ask for a new one.');
  }
  const inviter = invite.createdBy ? members.find((m) => m.userId === invite.createdBy) : undefined;
  // Two places with one name can't be told apart on "which one are you?": each gets a hint (GP11).
  const named = new Map<string, number>();
  for (const m of members) named.set(m.name.trim().toLowerCase(), (named.get(m.name.trim().toLowerCase()) ?? 0) + 1);
  res.json({
    group: { id: invite.group.id, name: invite.group.name, colorIndex: invite.group.colorIndex },
    members: members.map((m) => ({
      id: m.id, name: m.name, claimed: m.userId !== null,
      hint: (named.get(m.name.trim().toLowerCase()) ?? 0) > 1 ? sameNameHint(m) : null,
    })),
    alreadyMember,
    /** The person this link is for, when it is a personal one: "Is this you?" */
    for: meant && !meant.userId ? { id: meant.id, name: meant.name } : null,
    invitedBy: inviter?.name ?? null,
    expiresAt: invite.expiresAt,
  });
});

/** Join the group: claim an existing member ("I'm Rohan") or join as someone new. */
invitesRouter.post('/:code/accept', inviteLimiter, async (req, res) => {
  if (!config.FEATURE_INVITES) throw unavailable('Invites are paused for a moment. Try again later.');
  const userId = me(req);
  const invite = await liveInvite((req.params as { code: string }).code);
  const picked = body(req, z.object({ memberId: uuid.optional() }).default({}));
  // A personal invite joins as the person it was made for, whatever is asked.
  const memberId = invite.memberId ?? picked.memberId;
  const groupId = invite.groupId;
  const already = await prisma.groupMember.findFirst({ where: { groupId, userId, leftAt: null } });
  if (already) return res.json({ groupId, memberId: already.id, joined: false });

  const user = await prisma.user.findUniqueOrThrow({ where: { id: userId } });
  const joined = await groupTransaction(async (tx) => {
    // One join at a time per group: a second tap, or a second person after the same place, sees the first.
    await lockGroup(tx, groupId);
    const mine = await tx.groupMember.findFirst({ where: { groupId, userId, leftAt: null } });
    if (mine) return { id: mine.id, joined: false };
    // A group whose owner left with nobody to take over: the first person to join looks after it.
    const owned = await tx.groupMember.count({ where: { groupId, leftAt: null, role: 'owner', userId: { not: null } } });
    let id: string;
    if (memberId) {
      const target = await tx.groupMember.findFirst({ where: { id: memberId, groupId, leftAt: null } });
      if (!target || UNCLAIMABLE.includes(target.role)) throw notFound('That person is not in this group');
      if (target.userId) throw conflict('Someone has already joined as that person');
      // Their own name takes over from the one they were added by ("Arnavv" becomes "Arnav"). What the row held
      // stays with it, so undoing the join can put it back.
      const kept = { ...((target.extra ?? {}) as Record<string, unknown>), [BEFORE_JOIN]: {
        name: target.name, phone: target.phone, upi: target.upi, upiSetBy: target.upiSetBy, upiSetAt: target.upiSetAt?.toISOString() ?? null,
      } };
      const role = owned === 0 ? 'owner' : target.role === 'guest' ? 'member' : target.role;
      await tx.groupMember.update({ where: { id: memberId }, data: {
        userId, name: user.name || target.name, phone: user.phone ?? target.phone, upi: user.upi ?? target.upi, role, extra: kept as object,
        // Their own UPI ID from now: an earlier "changed by" no longer applies to it (GP6). It replaces the one they
        // were added with; without one, the old one stays as it was (UP5).
        contactChangedBy: null, contactChangedAt: null,
        ...(user.upi ? upiSource(user.upi, userId) : {}),
      } });
      await bump(tx, 'group_members', memberId);
      id = memberId;
    } else {
      // A new place counts towards the group's limit, as one added by name does (GP10).
      if (await tx.groupMember.count({ where: { groupId, leftAt: null } }) >= MAX_MEMBERS) {
        throw badRequest(`This group is full: a group can have up to ${MAX_MEMBERS} people`);
      }
      id = randomUUID();
      await tx.groupMember.create({ data: { id, groupId, userId, name: user.name || 'New member', phone: user.phone, upi: user.upi, ...upiSource(user.upi, userId), ...(owned === 0 ? { role: 'owner' } : {}) } });
    }
    const name = (await tx.groupMember.findUniqueOrThrow({ where: { id } })).name;
    // Joined as that person: their personal links are spent.
    if (memberId) await tx.invite.deleteMany({ where: { memberId } });
    await groupEvent(tx, groupId, userId, 'member.joined', { memberId: id, name },
      { title: invite.group.name, body: `${name} joined the group` });
    return { id, joined: true };
  });
  res.status(joined.joined ? 201 : 200).json({ groupId, memberId: joined.id, joined: joined.joined });
});
