import { prisma } from '../lib/db.js';
import { HttpError } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { copyPrefix, deletePrefix } from '../lib/s3.js';
import { forgetSessions } from '../lib/sessionCache.js';

/**
 * Merges the account `fromId` into `intoId`: someone who made two accounts (say one with Apple, one with
 * Google) links the second sign-in from the first and keeps everything in one.
 *
 * - Personal records move over. Where both have the same record (`settings/me`, `plan/me`), `intoId`'s stays.
 * - Group memberships, devices and receipt photos move over, and the other account's sign-ins (Apple, Google,
 *   phone, email) go on `intoId` where it doesn't have its own.
 * - The other account is then deleted (its sessions end, so it's signed out everywhere).
 *
 * Refused while both accounts are in the same group: each has its own share there, and one person can't be
 * two members. Leaving the group from one account first (once settled) clears the way.
 */
export async function mergeAccounts(intoId: string, fromId: string) {
  const shared = await prisma.$queryRaw<{ name: string }[]>`
    SELECT g.name FROM group_members m JOIN groups g ON g.id = m.group_id
    WHERE m.user_id IN (${intoId}::uuid, ${fromId}::uuid) AND m.left_at IS NULL AND g.deleted = false
    GROUP BY g.id, g.name HAVING count(DISTINCT m.user_id) = 2`;
  if (shared.length) {
    const names = shared.map((s) => s.name).join(', ');
    throw new HttpError(409, 'merge_shared_group',
      `Both accounts are in ${names}. Leave ${shared.length === 1 ? 'it' : 'them'} from one account first, then merge.`);
  }

  // Receipt photos are kept under each account's folder: copy them across first (safe to repeat).
  const fromPrefix = `receipts/${fromId}/`;
  const intoPrefix = `receipts/${intoId}/`;
  await copyPrefix(fromPrefix, intoPrefix);
  const sessions = await prisma.session.findMany({ where: { userId: fromId }, select: { id: true } });

  await prisma.$transaction(async (tx) => {
    // Personal records: the account being kept wins where both have one.
    await tx.$executeRaw`
      DELETE FROM records i WHERE i.user_id = ${intoId}::uuid AND i.deleted
        AND EXISTS (SELECT 1 FROM records f WHERE f.user_id = ${fromId}::uuid AND f.entity = i.entity AND f.id = i.id)`;
    await tx.$executeRaw`
      DELETE FROM records f WHERE f.user_id = ${fromId}::uuid
        AND EXISTS (SELECT 1 FROM records i WHERE i.user_id = ${intoId}::uuid AND i.entity = f.entity AND i.id = f.id)`;
    // updated_at stays: the app dates older rows by it (MonthStamp).
    await tx.$executeRaw`
      UPDATE records SET user_id = ${intoId}::uuid, seq = nextval('records_seq'),
        data = replace(data::text, ${fromPrefix}, ${intoPrefix})::jsonb
      WHERE user_id = ${fromId}::uuid`;

    // Groups: the memberships, and who made what.
    await tx.$executeRaw`
      UPDATE group_members SET user_id = ${intoId}::uuid, seq = nextval('group_seq'), updated_at = now()
      WHERE user_id = ${fromId}::uuid`;
    await tx.$executeRaw`UPDATE groups SET created_by = ${intoId}::uuid WHERE created_by = ${fromId}::uuid`;
    await tx.$executeRaw`
      UPDATE expenses SET created_by = CASE WHEN created_by = ${fromId}::uuid THEN ${intoId}::uuid ELSE created_by END,
        receipt_key = replace(receipt_key, ${fromPrefix}, ${intoPrefix})
      WHERE created_by = ${fromId}::uuid OR receipt_key LIKE ${fromPrefix + '%'}`;
    await tx.$executeRaw`UPDATE settlements SET created_by = ${intoId}::uuid WHERE created_by = ${fromId}::uuid`;
    await tx.$executeRaw`UPDATE invites SET created_by = ${intoId}::uuid WHERE created_by = ${fromId}::uuid`;
    await tx.$executeRaw`UPDATE group_events SET actor_id = ${intoId}::uuid WHERE actor_id = ${fromId}::uuid`;

    // This phone's push goes to the kept account.
    await tx.device.updateMany({ where: { userId: fromId }, data: { userId: intoId } });

    // Sign-ins: freed from the other account first (they're unique), then kept where this one has none.
    const [into, from] = await Promise.all([
      tx.user.findUniqueOrThrow({ where: { id: intoId } }),
      tx.user.findUniqueOrThrow({ where: { id: fromId } }),
    ]);
    await tx.user.update({ where: { id: fromId }, data: { phone: null, appleSub: null, googleSub: null } });
    await tx.user.update({
      where: { id: intoId },
      data: {
        ...(!into.phone && from.phone ? { phone: from.phone } : {}),
        ...(!into.appleSub && from.appleSub ? { appleSub: from.appleSub, appleRefreshToken: from.appleRefreshToken } : {}),
        ...(!into.googleSub && from.googleSub ? { googleSub: from.googleSub } : {}),
        ...(!into.email && from.email ? { email: from.email } : {}),
        ...(!into.name && from.name ? { name: from.name } : {}),
        ...(!into.upi && from.upi ? { upi: from.upi } : {}),
      },
    });
    await tx.user.delete({ where: { id: fromId } });
  });

  await forgetSessions(sessions.map((s) => s.id));
  // After the merge, so a storage hiccup can't undo it. Logged, not retried.
  await deletePrefix(fromPrefix).catch((err) => logger.error({ err, fromId }, 'deleting merged receipts failed'));
  logger.info({ intoId, fromId }, 'accounts merged');
}
