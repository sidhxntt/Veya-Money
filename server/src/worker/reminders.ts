import { prisma } from '../lib/db.js';
import { enqueuePush } from '../lib/queue.js';
import { inr } from '../services/groups.js';

const DAY = 24 * 3600_000;
const IST = 5.5 * 3600_000;

/** Today's calendar date in India, shifted by `plus` days. */
function istDate(now: Date, plus: number) {
  const d = new Date(now.getTime() + IST + plus * DAY);
  return { y: d.getUTCFullYear(), m: d.getUTCMonth(), d: d.getUTCDate() };
}
const daysIn = (y: number, m: number) => new Date(Date.UTC(y, m + 1, 0)).getUTCDate();
/** A bill due on the 31st falls on the 30th in a 30-day month. */
const fallsOn = (dueDay: number, date: { y: number; m: number; d: number }) => Math.min(dueDay, daysIn(date.y, date.m)) === date.d;

type Due = { userId: string; id: string; name: string; amount: number; when: 'today' | 'soon' };

/**
 * Finds unpaid bills and EMIs that fall due today or in 3 days, and queues one push per item.
 * The phone schedules its own local reminders too; this covers a second device and a phone that
 * hasn't opened the app in a while.
 *
 * Bills and EMIs are read a page at a time (in primary-key order), so memory stays flat however
 * many users there are. `pageSize` is only changed by tests.
 */
export async function runDailyReminders(now = new Date(), pageSize = 1000): Promise<Due[]> {
  const today = istDate(now, 0);
  const soon = istDate(now, 3);

  const due: Due[] = [];
  let after: { userId: string; entity: string; id: string } | undefined;
  for (;;) {
    // Rows after the last one seen. A plain filter, not Prisma's `cursor`, so it still works if that
    // row is removed mid-run (an account deleted while this runs).
    const past = after && {
      OR: [
        { userId: { gt: after.userId } },
        { userId: after.userId, entity: { gt: after.entity } },
        { userId: after.userId, entity: after.entity, id: { gt: after.id } },
      ],
    };
    const rows = await prisma.record.findMany({
      where: { entity: { in: ['bill', 'emi'] }, deleted: false, ...past },
      select: { userId: true, entity: true, id: true, data: true },
      orderBy: [{ userId: 'asc' }, { entity: 'asc' }, { id: 'asc' }],
      take: pageSize,
    });

    for (const r of rows) {
      const data = r.data as Record<string, unknown>;
      const day = Number(r.entity === 'bill' ? data.due : data.day);
      const paid = r.entity === 'bill' ? data.paid === true : data.paidThisMonth === true;
      if (!Number.isInteger(day) || paid) continue;
      if (r.entity === 'emi' && Number(data.monthsLeft) <= 0) continue;
      const when = fallsOn(day, today) ? 'today' : fallsOn(day, soon) ? 'soon' : null;
      if (!when) continue;
      due.push({ userId: r.userId, id: r.id, name: String(data.name ?? 'A bill'), amount: Number(data.amount ?? 0), when });
    }

    if (rows.length < pageSize) break;
    const last = rows.at(-1)!;
    after = { userId: last.userId, entity: last.entity, id: last.id };
  }

  for (const d of due) {
    await enqueuePush({
      userIds: [d.userId],
      title: d.when === 'today' ? `${d.name} is due today` : `${d.name} is due in 3 days`,
      body: `${inr(d.amount)} · tap to mark it paid`,
      link: 'veyamoney://bills',
      collapseId: `bill-${d.id}`,
      topic: 'Bills',
    });
  }
  return due;
}
