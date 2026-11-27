import { prisma } from '../lib/db.js';

const DAY = 24 * 3600_000;

/**
 * Clears rows that are only needed for a while, so these tables don't grow forever:
 * - sign-in codes a day after they expire (the hourly send limit only looks back an hour),
 * - Idempotency-Key replies after their 24 hours,
 * - sessions once their refresh token has expired (revoked ones are kept until then, to spot replays),
 * - invites a week after they expire, so an old link still says "expired" for a while.
 */
export async function runCleanup(now = new Date()) {
  const ago = (days: number) => new Date(now.getTime() - days * DAY);
  const [otpCodes, idempotencyKeys, sessions, invites] = await Promise.all([
    prisma.otpCode.deleteMany({ where: { expiresAt: { lt: ago(1) } } }),
    prisma.idempotencyKey.deleteMany({ where: { createdAt: { lt: ago(1) } } }),
    prisma.session.deleteMany({ where: { expiresAt: { lt: now } } }),
    prisma.invite.deleteMany({ where: { expiresAt: { lt: ago(7) } } }),
  ]);
  return { otpCodes: otpCodes.count, idempotencyKeys: idempotencyKeys.count, sessions: sessions.count, invites: invites.count };
}
