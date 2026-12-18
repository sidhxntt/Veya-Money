import { prisma } from '../lib/db.js';
import { enqueuePushes } from '../lib/queue.js';
import { remindersQueued } from '../lib/metrics.js';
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

/** "2026-12" for a date. */
const monthOf = (date: { y: number; m: number }) => `${date.y}-${String(date.m + 1).padStart(2, '0')}`;

/** A month index (year × 12 + month − 1) from "2026-12", or null. */
function monthIndex(text: unknown): number | null {
  if (typeof text !== 'string') return null;
  const m = /^(\d{4})-(\d{2})/.exec(text);
  if (!m) return null;
  const month = Number(m[2]);
  return month >= 1 && month <= 12 ? Number(m[1]) * 12 + month - 1 : null;
}

/**
 * Whether a bill is due in a month at all: a quarterly, yearly or one-off bill only in its own months, counted from
 * `fromMonth` (the app's BillSchedule.swift). Bills without one (monthly, or from older apps) are due every month.
 */
export function billDueIn(data: Record<string, unknown>, date: { y: number; m: number }): boolean {
  const start = monthIndex(data.fromMonth);
  if (start === null) return true;
  const month = date.y * 12 + date.m;
  const step = data.repeats === 'Quarterly' ? 3 : data.repeats === 'Yearly' ? 12 : data.repeats === 'Once' ? 0 : 1;
  if (step === 0) return month === start;
  return (((month - start) % step) + step) % step === 0;
}

/**
 * The reminder's line. A bank SMS may have ticked the bill off on the phone in the background a moment ago, before
 * the server heard (RP11), so it never says the bill is unpaid: "if you haven't paid".
 */
export const reminderBody = (paise: number) => `${inr(paise)} · if you haven't paid yet, tap to mark it paid`;

type Due = { userId: string; id: string; name: string; amount: number; when: 'today' | 'soon'; changedAt: number };

/**
 * Finds unpaid bills and EMIs that fall due today or in 3 days, and queues one push per item.
 * The app schedules the same reminders on the phone (Notifications.scheduleBillReminders), so the push skips
 * phones that do and have opened lately (worker/push.ts `remindsItself`): it reaches older app versions and
 * phones that haven't opened the app in weeks.
 *
 * A quarterly, yearly or one-off bill reminds only in its own months (`billDueIn`), and one skipped for the month
 * doesn't remind that month.
 *
 * "Paid" is only true of one month: the record says which (`forMonth`, written by the app's MonthRoll), or for one
 * from an older app, the month it was last saved in. A bill paid in December still reminds in January, even if
 * the app hasn't been opened since.
 *
 * Bills and EMIs are read a page at a time (in primary-key order), so memory stays flat however
 * many users there are. `pageSize` is only changed by tests.
 */
export async function runDailyReminders(now = new Date(), pageSize = 1000): Promise<Due[]> {
  const today = istDate(now, 0);
  const soon = istDate(now, 3);

  // Only bills and EMIs whose due day lands today or in 3 days: a bill due on the 31st falls on the
  // last day of a shorter month, so on that day every later due day counts too.
  const days = new Set<string>();
  for (const date of [today, soon]) {
    const last = daysIn(date.y, date.m);
    for (let d = date.d; d <= (date.d === last ? 31 : date.d); d++) days.add(String(d));
  }

  const due: Due[] = [];
  let after = { userId: '00000000-0000-0000-0000-000000000000', entity: '', id: '' };
  for (;;) {
    // A page at a time in primary-key order, after the last row seen (still right if that row is deleted mid-run).
    const rows = await prisma.$queryRaw<{ userId: string; entity: string; id: string; data: Record<string, unknown>; updatedAt: Date }[]>`
      SELECT user_id AS "userId", entity, id, data, updated_at AS "updatedAt" FROM records
      WHERE entity IN ('bill', 'emi') AND NOT deleted
        AND (CASE WHEN entity = 'bill' THEN data->>'due' ELSE data->>'day' END) = ANY(${[...days]}::text[])
        AND (user_id, entity, id) > (${after.userId}::uuid, ${after.entity}, ${after.id})
      ORDER BY user_id, entity, id
      LIMIT ${pageSize}`;

    for (const r of rows) {
      const data = r.data;
      const day = Number(r.entity === 'bill' ? data.due : data.day);
      const paid = r.entity === 'bill' ? data.paid === true : data.paidThisMonth === true;
      if (!Number.isInteger(day)) continue;
      if (r.entity === 'emi' && Number(data.monthsLeft) <= 0) continue;
      const savedFor = typeof data.forMonth === 'string' ? data.forMonth : monthOf(istDate(r.updatedAt, 0));
      const paidFor = !paid ? '' : savedFor;
      // Skipped for the month it was saved for (a payment holiday, or paid some other way).
      const skippedFor = data.skipped === true ? savedFor : '';
      const owed = (date: typeof today) =>
        fallsOn(day, date) && paidFor < monthOf(date) && skippedFor !== monthOf(date)
        && (r.entity !== 'bill' || billDueIn(data, date));
      const when = owed(today) ? 'today' : owed(soon) ? 'soon' : null;
      if (!when) continue;
      due.push({ userId: r.userId, id: r.id, name: String(data.name ?? 'A bill'), amount: Number(data.amount ?? 0), when, changedAt: r.updatedAt.getTime() });
    }

    if (rows.length < pageSize) break;
    const last = rows.at(-1)!;
    after = { userId: last.userId, entity: last.entity, id: last.id };
  }

  remindersQueued.inc(due.length);
  await enqueuePushes(due.map((d) => ({
    userIds: [d.userId],
    title: d.when === 'today' ? `${d.name} is due today` : `${d.name} is due in 3 days`,
    body: reminderBody(d.amount),
    link: 'veyamoney://bills',
    collapseId: `bill-${d.id}`,
    topic: 'Bills' as const,
    changedAt: d.changedAt,
  })));
  return due;
}
