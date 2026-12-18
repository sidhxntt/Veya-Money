import { prisma } from '../lib/db.js';
import { logger } from '../lib/logger.js';
import { deleteKeys, listFiles } from '../lib/s3.js';

const DAY = 24 * 3600_000;

/** Deleted group expenses, settle-ups and groups can be brought back for 30 days (routes/groups.ts); then they go. */
export const DELETED_GROUP_DAYS = 30;
/** Deleted personal records stay as markers for 90 days, so a phone that's been away a while still hears of the delete. */
export const DELETED_RECORD_DAYS = 90;
/** A push token no phone has registered again for a year belongs to a phone nobody uses. */
export const UNUSED_DEVICE_DAYS = 365;

/** Of these receipt photos, the ones nothing points to any more (no expense, no personal record). */
async function unreferenced(keys: string[]): Promise<string[]> {
  if (keys.length === 0) return [];
  const used = await prisma.$queryRaw<{ key: string }[]>`
    SELECT k.key FROM unnest(${keys}::text[]) AS k(key)
    WHERE EXISTS (SELECT 1 FROM expenses e WHERE e.receipt_key = k.key)
       OR EXISTS (SELECT 1 FROM records r WHERE r.data->>'receiptKey' = k.key)`;
  const kept = new Set(used.map((u) => u.key));
  return [...new Set(keys)].filter((k) => !kept.has(k));
}

/**
 * Rows that were deleted long enough ago (OP1), and the receipt photos only they pointed to (LP8): deleted group
 * expenses and settle-ups once they can't be brought back, groups deleted as long ago, groups nobody with the app is
 * in any more, and deleted personal records after 90 days. Phones pull everything once a day, so a delete marker
 * isn't needed past that; 90 days is generous.
 */
export async function purgeDeleted(now = new Date()) {
  const ago = (days: number) => new Date(now.getTime() - days * DAY);
  const groupCutoff = ago(DELETED_GROUP_DAYS);
  // Groups to remove whole: deleted and past the restore window, or with nobody on the app left in them.
  const goneGroups = await prisma.$queryRaw<{ id: string }[]>`
    SELECT g.id FROM groups g
    WHERE (g.deleted AND g.updated_at < ${groupCutoff})
       OR (g.updated_at < ${groupCutoff} AND NOT EXISTS (
            SELECT 1 FROM group_members m WHERE m.group_id = g.id AND m.user_id IS NOT NULL AND m.left_at IS NULL))`;
  const groupIds = goneGroups.map((g) => g.id);
  const photos = [
    ...(await prisma.expense.findMany({
      where: { receiptKey: { not: null }, OR: [{ groupId: { in: groupIds } }, { deleted: true, updatedAt: { lt: groupCutoff } }] },
      select: { receiptKey: true },
    })).flatMap((e) => (e.receiptKey ? [e.receiptKey] : [])),
    ...(await prisma.$queryRaw<{ key: string }[]>`
      SELECT data->>'receiptKey' AS key FROM records
      WHERE deleted AND updated_at < ${ago(DELETED_RECORD_DAYS)} AND data->>'receiptKey' IS NOT NULL`).map((r) => r.key),
  ];
  const [groups, expenses, settlements, records] = await prisma.$transaction([
    prisma.group.deleteMany({ where: { id: { in: groupIds } } }),
    prisma.expense.deleteMany({ where: { deleted: true, updatedAt: { lt: groupCutoff } } }),
    prisma.settlement.deleteMany({ where: { deleted: true, updatedAt: { lt: groupCutoff } } }),
    prisma.record.deleteMany({ where: { deleted: true, updatedAt: { lt: ago(DELETED_RECORD_DAYS) } } }),
  ]);
  // A photo another expense or record still shows (a copy on a personal payment) stays.
  const unused = await unreferenced(photos);
  const removedPhotos = await deleteKeys(unused).catch((err) => {
    logger.warn({ err }, 'receipt photos of purged rows not removed');
    return 0;
  });
  return { groups: groups.count, expenses: expenses.count, settlements: settlements.count, records: records.count, photos: removedPhotos };
}

/**
 * The weekly sweep (LP8): receipt photos in storage that nothing points to (uploaded for a payment that was never
 * saved, or left by a path that didn't delete its photo). Only ones over two days old, so a photo uploaded just
 * before its payment is saved is never taken.
 */
export async function sweepReceipts(now = new Date()): Promise<number> {
  const before = new Date(now.getTime() - 2 * DAY);
  let removed = 0;
  let page: string[] = [];
  const flush = async () => {
    removed += await deleteKeys(await unreferenced(page));
    page = [];
  };
  for await (const file of listFiles('receipts/')) {
    if (file.modified >= before) continue;
    page.push(file.key);
    if (page.length >= 1000) await flush();
  }
  await flush();
  return removed;
}

/** Sunday in India: the day the weekly sweep runs with the daily cleanup. */
const sundayInIndia = (now: Date) => new Date(now.getTime() + 5.5 * 3600_000).getUTCDay() === 0;

/**
 * Clears rows that are only needed for a while, so these tables don't grow forever:
 * - Idempotency-Key replies after their 24 hours,
 * - sessions once their refresh token has expired (revoked ones are kept until then, to spot replays),
 * - invites a week after they expire, so an old link still says "expired" for a while,
 * - Wren's daily token counts after 90 days (the cap only reads today's),
 * - group activity after a year (balances come from the expenses, not from this log),
 * - push tokens of accounts with no live session left (signed out everywhere, or every session expired): the
 *   app registers its token again the next time someone signs in on that phone; and any not registered again for a
 *   year (OP1),
 * - deleted rows past their time, with their receipt photos (`purgeDeleted`), and on Sundays photos nothing points
 *   to (`sweepReceipts`).
 */
export async function runCleanup(now = new Date()) {
  const ago = (days: number) => new Date(now.getTime() - days * DAY);
  const [idempotencyKeys, sessions, invites, aiUsage, groupEvents] = await Promise.all([
    prisma.idempotencyKey.deleteMany({ where: { createdAt: { lt: ago(1) } } }),
    prisma.session.deleteMany({ where: { expiresAt: { lt: now } } }),
    prisma.invite.deleteMany({ where: { expiresAt: { lt: ago(7) } } }),
    prisma.aiUsage.deleteMany({ where: { day: { lt: ago(90) } } }),
    prisma.groupEvent.deleteMany({ where: { createdAt: { lt: ago(365) } } }),
  ]);
  const devices = await prisma.$executeRaw`
    DELETE FROM devices d WHERE NOT EXISTS (
      SELECT 1 FROM sessions s WHERE s.user_id = d.user_id AND s.revoked_at IS NULL AND s.expires_at > ${now})`;
  const unusedDevices = await prisma.device.deleteMany({ where: { updatedAt: { lt: ago(UNUSED_DEVICE_DAYS) } } });
  const purged = await purgeDeleted(now);
  const swept = sundayInIndia(now) ? await sweepReceipts(now).catch((err) => {
    logger.warn({ err }, 'weekly receipt sweep failed');
    return 0;
  }) : 0;
  return {
    devices: devices + unusedDevices.count,
    idempotencyKeys: idempotencyKeys.count, sessions: sessions.count, invites: invites.count,
    aiUsage: aiUsage.count, groupEvents: groupEvents.count,
    purged, sweptPhotos: swept,
  };
}
