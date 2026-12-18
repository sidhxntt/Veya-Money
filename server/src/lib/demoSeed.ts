/**
 * The demo account and everything the app shows for it: payments, bills, budgets,
 * goals, the money plan, ten shared groups… The data lives in prisma/seed-data.json (money in paise,
 * ids as the app made them).
 *
 * - `seedDemo(false)` only adds what's missing, leaving anything already there alone.
 * - `seedDemo(true)` puts the account back exactly as the file has it: records overwritten, ones the
 *   file doesn't have deleted, its groups rebuilt. The app pulls everything again on its next launch.
 *
 * In development the API calls `seedOnBoot()` as it starts: when the file has changed since it was
 * last applied, or a new month has begun, the account is restored from it, so the app always opens on the file's
 * data, rolled forward to the current month.
 *
 * Debug builds sign in to it with `POST /v1/auth/dev` and no phone (the Demo button on the sign-in screen).
 */
import { createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { isProd, isTest } from '../config.js';
import { prisma } from './db.js';
import { logger } from './logger.js';
import { recomputeBalances } from '../services/groups.js';

/** Shape of prisma/seed-data.json. Money is whole paise, as everywhere on the server. */
export interface SeedData {
  user: { phone: string; name: string; upi: string | null; gender: string; birthYear: number | null };
  records: { entity: string; id: string; data: unknown }[];
  groups: {
    id: string; name: string; colorIndex: number; tripMode: boolean; simplifyDebts: boolean; defaultSplit: string;
    countInSpending: boolean; hasKitty: boolean; budget: number | null; extra: unknown;
    /** `isMe` is the demo account's own row; it gets the account's name, phone and UPI. */
    members: { id: string; isMe: boolean; name: string; phone: string | null; upi: string | null; role: string; extra: unknown; left: boolean }[];
    expenses: {
      id: string; title: string; amount: number; category: string; spentOn: string; method: string | null; note: string;
      items: unknown[]; extra: unknown; payers: { memberId: string; amount: number }[]; splits: { memberId: string; amount: number }[];
    }[];
    settlements: { id: string; fromMember: string; toMember: string; amount: number; method: string | null; note: string; extra: unknown }[];
  }[];
}

/** The demo's friends who have the app and have joined their groups. The rest are only names, not joined yet. */
const DEMO_FRIENDS_ON_APP = ['rahul', 'ishita', 'arjun', 'neha', 'priya', 'sneha'];

const seedFile = new URL('../../prisma/seed-data.json', import.meta.url);
/** The hash of the file last applied, kept on the demo account so a wiped database is seeded again. The app ignores it. */
const marker = { entity: '_seed', id: 'applied' };

/** The demo account's phone number, as prisma/seed-data.json has it. */
export const demoPhone = (): string => (JSON.parse(readFileSync(seedFile, 'utf8')) as SeedData).user.phone;

/** Today in India: the month ("2026-12") and the day of the month. */
function istToday(now = new Date()): { month: string; day: number } {
  const ist = new Date(now.getTime() + 5.5 * 3600_000).toISOString();
  return { month: ist.slice(0, 7), day: Number(ist.slice(8, 10)) };
}

const monthIndex = (month: string) => Number(month.slice(0, 4)) * 12 + Number(month.slice(5, 7)) - 1;
const monthName = (index: number) => `${Math.floor(index / 12)}-${String((index % 12) + 1).padStart(2, '0')}`;
const daysIn = (index: number) => new Date(Date.UTC(Math.floor(index / 12), (index % 12) + 1, 0)).getUTCDate();

/**
 * The file is written as of one month (the one its records call "this month"), up to some day of it. This moves every
 * month and date in it forward to today's month, and spreads that month's days over the 1st to today, so the demo always
 * has this week, this month and the months before: never an empty one.
 */
export function rollForward(data: SeedData, now = new Date()): SeedData {
  const today = istToday(now);
  const found = data.records.map((r) => r.data as { inMonth?: unknown; monthsAgo?: unknown })
    .find((d) => typeof d?.inMonth === 'string' && typeof d.monthsAgo === 'number');
  if (!found) return data;
  const anchor = monthIndex(found.inMonth as string) + (found.monthsAgo as number);
  const current = monthIndex(today.month);
  const shift = current - anchor;

  // The last day the file has anything on in its own month.
  let lastDay = 1;
  const scan = (value: unknown): void => {
    if (Array.isArray(value)) return value.forEach(scan);
    if (value && typeof value === 'object') {
      const o = value as Record<string, unknown>;
      if (typeof o.inMonth === 'string' && monthIndex(o.inMonth) === anchor && typeof o.day === 'number') lastDay = Math.max(lastDay, o.day);
      return Object.values(o).forEach(scan);
    }
    if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value) && monthIndex(value) === anchor) {
      lastDay = Math.max(lastDay, Number(value.slice(8, 10)));
    }
  };
  scan(data);
  /** A day of the file's month, as a day of this month: spread over the 1st to today. */
  const spread = (day: number) => Math.min(Math.max(Math.round((day * today.day) / lastDay), 1), today.day);

  const move = (value: unknown): unknown => {
    if (Array.isArray(value)) return value.map(move);
    if (value && typeof value === 'object') {
      const out: Record<string, unknown> = {};
      for (const [key, v] of Object.entries(value)) out[key] = move(v);
      // Dated by month and day ("inMonth" beside "day").
      if (typeof out.inMonth === 'string' && monthIndex(out.inMonth) === current && typeof out.day === 'number') out.day = spread(out.day);
      return out;
    }
    if (typeof value !== 'string') return value;
    const date = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
    if (date) {
      const index = monthIndex(value) + shift;
      const day = index === current ? spread(Number(date[3])) : Math.min(Number(date[3]), daysIn(index));
      return `${monthName(index)}-${String(day).padStart(2, '0')}`;
    }
    if (/^\d{4}-\d{2}$/.test(value)) return monthName(monthIndex(value) + shift);
    return value;
  };
  return move(data) as SeedData;
}

export async function seedDemo(restore: boolean): Promise<string> {
  const data = rollForward(JSON.parse(readFileSync(seedFile, 'utf8')) as SeedData);

  const user = await prisma.user.upsert({
    where: { phone: data.user.phone },
    create: data.user,
    update: restore ? { name: data.user.name, upi: data.user.upi, gender: data.user.gender, birthYear: data.user.birthYear } : {},
  });

  for (const r of data.records) {
    await prisma.record.upsert({
      where: { userId_entity_id: { userId: user.id, entity: r.entity, id: r.id } },
      create: { userId: user.id, entity: r.entity, id: r.id, data: r.data as object },
      update: restore ? { data: r.data as object, deleted: false, version: { increment: 1 }, updatedAt: new Date() } : {},
    });
  }

  if (restore) {
    // Anything the app added since goes, so the account matches the file.
    const keep = new Set(data.records.map((r) => `${r.entity}/${r.id}`));
    const live = await prisma.record.findMany({ where: { userId: user.id, deleted: false }, select: { entity: true, id: true } });
    for (const r of live) {
      if (keep.has(`${r.entity}/${r.id}`)) continue;
      await prisma.record.update({
        where: { userId_entity_id: { userId: user.id, entity: r.entity, id: r.id } },
        data: { deleted: true, version: { increment: 1 }, updatedAt: new Date() },
      });
    }
    // Move every record past the cursor of any earlier pull, so a phone that syncs by cursor sees the change.
    await prisma.$executeRaw`UPDATE records SET seq = nextval('records_seq') WHERE user_id = ${user.id}::uuid`;
    // The groups the demo account made are rebuilt from the file.
    const ids = data.groups.map((g) => g.id);
    await prisma.group.deleteMany({ where: { OR: [{ id: { in: ids } }, { createdBy: user.id }] } });
  }

  // Friends who have the app: each gets an account, so they show in People and as joined in their groups.
  // Phone numbers starting 0 are never real Indian mobiles, so nobody can sign in as them.
  const friendAccounts = new Map<string, string>();
  for (const [index, personId] of DEMO_FRIENDS_ON_APP.entries()) {
    const member = data.groups.flatMap((g) => g.members).find((m) => (m.extra as { personId?: string } | null)?.personId === personId);
    if (!member) continue;
    const phone = `+9100000000${String(index + 1).padStart(2, '0')}`;
    const friend = await prisma.user.upsert({
      where: { phone },
      create: { phone, name: member.name, upi: member.upi, gender: (member.extra as { gender?: string }).gender ?? 'unspecified' },
      update: {},
    });
    friendAccounts.set(personId, friend.id);
  }

  for (const g of data.groups) {
    if (await prisma.group.findUnique({ where: { id: g.id } })) continue;
    await prisma.$transaction(async (tx) => {
      await tx.group.create({
        data: {
          id: g.id, name: g.name, colorIndex: g.colorIndex, tripMode: g.tripMode, simplifyDebts: g.simplifyDebts,
          defaultSplit: g.defaultSplit, countInSpending: g.countInSpending, hasKitty: g.hasKitty,
          budget: g.budget, extra: g.extra as object, createdBy: user.id,
        },
      });
      for (const m of g.members) {
        await tx.groupMember.create({
          data: {
            id: m.id, groupId: g.id, name: m.isMe ? user.name : m.name,
            userId: m.isMe ? user.id : (friendAccounts.get((m.extra as { personId?: string } | null)?.personId ?? '') ?? null),
            phone: m.isMe ? user.phone : m.phone, upi: m.isMe ? user.upi : m.upi, role: m.isMe ? 'owner' : m.role,
            extra: m.extra as object, leftAt: m.left ? new Date() : null,
          },
        });
      }
      for (const e of g.expenses) {
        await tx.expense.create({
          data: {
            id: e.id, groupId: g.id, title: e.title, amount: e.amount, category: e.category, spentOn: e.spentOn,
            method: e.method, note: e.note, items: e.items as object[], extra: e.extra as object, createdBy: user.id,
            payers: { create: e.payers },
            splits: { create: e.splits },
          },
        });
      }
      for (const s of g.settlements) {
        await tx.settlement.create({
          data: {
            id: s.id, groupId: g.id, fromMember: s.fromMember, toMember: s.toMember, amount: s.amount,
            method: s.method, note: s.note, extra: s.extra as object, createdBy: user.id,
          },
        });
      }
      await tx.groupEvent.create({ data: { groupId: g.id, actorId: user.id, kind: 'group.created', payload: { name: g.name } } });
      await recomputeBalances(tx, g.id);
    });
  }

  return `${restore ? 'Restored' : 'Seeded'} ${data.records.length} records and ${data.groups.length} groups. Demo account: user ${user.id}.`;
}

/** Development only: restores the demo account when prisma/seed-data.json has changed since last time. */
export async function seedOnBoot(): Promise<void> {
  if (isProd || isTest || !existsSync(seedFile)) return;
  try {
    // The day is part of it: on a new day the demo is rolled forward again (see `rollForward`).
    const hash = createHash('sha256').update(readFileSync(seedFile)).update(new Date(Date.now() + 5.5 * 3600_000).toISOString().slice(0, 10)).digest('hex');
    const { user: demo } = JSON.parse(readFileSync(seedFile, 'utf8')) as SeedData;
    const user = await prisma.user.findUnique({ where: { phone: demo.phone } });
    if (user) {
      const applied = await prisma.record.findUnique({ where: { userId_entity_id: { userId: user.id, ...marker } } });
      if (!applied?.deleted && (applied?.data as { hash?: string } | undefined)?.hash === hash) return;
    }
    logger.info(await seedDemo(true));
    const userId = (await prisma.user.findUniqueOrThrow({ where: { phone: demo.phone } })).id;
    await prisma.record.upsert({
      where: { userId_entity_id: { userId, ...marker } },
      create: { userId, ...marker, data: { hash } },
      update: { data: { hash }, deleted: false },
    });
  } catch (error) {
    logger.error({ err: error }, 'demo seed failed');
  }
}
