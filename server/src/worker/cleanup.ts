import { prisma } from '../lib/db.js';

const DAY = 24 * 3600_000;

/**
 * Clears rows that are only needed for a while, so these tables don't grow forever:
 * - Idempotency-Key replies after their 24 hours,
 * - sessions once their refresh token has expired (revoked ones are kept until then, to spot replays),
 * - invites a week after they expire, so an old link still says "expired" for a while,
 * - Wren's daily token counts after 90 days (the cap only reads today's),
 * - group activity after a year (balances come from the expenses, not from this log),
 * - push tokens of accounts with no live session left (signed out everywhere, or every session expired): the
 *   app registers its token again the next time someone signs in on that phone.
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
  return {
    devices,
    idempotencyKeys: idempotencyKeys.count, sessions: sessions.count, invites: invites.count,
    aiUsage: aiUsage.count, groupEvents: groupEvents.count,
  };
}
