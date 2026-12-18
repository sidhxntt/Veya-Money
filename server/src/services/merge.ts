import { prisma } from '../lib/db.js';
import { HttpError } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { copyPrefix, deletePrefix } from '../lib/s3.js';
import { forgetSessions } from '../lib/sessionCache.js';

/**
 * Merges the account `fromId` into `intoId`: someone who made two accounts (say one with Apple, one with
 * Google) links the second sign-in from the first and keeps everything in one.
 *
 * - Personal records move over. Where both have the same record, `intoId`'s stays (its plan, `plan/me`), except
 *   the settings (`settings/me`): there the two account lists, their balances, their switches and their deleted-SMS
 *   lists are combined (`mergeSettings`).
 * - Group memberships, devices and receipt photos move over, and the other account's sign-ins (Apple, Google,
 *   phone, email) go on `intoId` where it doesn't have its own.
 * - The other account is then deleted (its sessions end, so it's signed out everywhere).
 *
 * Refused while both accounts are in the same group: each has its own share there, and one person can't be
 * two members. Leaving the group from one account first (once settled) clears the way.
 */
type Json = Record<string, unknown>;
const isObject = (v: unknown): v is Json => !!v && typeof v === 'object' && !Array.isArray(v);

/**
 * The kept account's settings, with the other account's accounts and cards, balances, switches and deleted SMS
 * added. Where both have the same one, the kept account's wins. Both shapes are written: the current lists
 * (`ownAccounts`, `accountBalances`, `sourcesIncluded`) and the per-bank maps older app versions read.
 */
export function mergeSettings(into: Json, from: Json): Json {
  const out: Json = { ...into };
  // An older app kept one account per bank (`accountDigits`) and balances by bank (`balances`).
  const accountsOf = (s: Json): Json[] =>
    Array.isArray(s.ownAccounts) ? s.ownAccounts.filter(isObject)
      : isObject(s.accountDigits) ? Object.entries(s.accountDigits).map(([bank, digits]) => ({ bank, digits, kind: 'savings' }))
      : [];
  const key = (a: Json) => `${String(a.bank)}-${String(a.digits)}`;
  const kept = accountsOf(into);
  const seen = new Set(kept.map(key));
  const accounts = [...kept, ...accountsOf(from).filter((a) => !seen.has(key(a)))];
  if (accounts.length) out.ownAccounts = accounts;
  const balancesOf = (s: Json): Json => (isObject(s.accountBalances) ? s.accountBalances : isObject(s.balances) ? s.balances : {});
  const balances = { ...balancesOf(from), ...balancesOf(into) };
  if (Object.keys(balances).length) out.accountBalances = balances;
  for (const field of ['sourcesIncluded', 'accountIncluded', 'accountDigits', 'balances', 'deletedAlerts']) {
    if (isObject(from[field])) out[field] = { ...from[field], ...(isObject(into[field]) ? into[field] : {}) };
  }
  return out;
}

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
    // Settings: both accounts' lists of accounts and cards, balances and deleted SMS, kept in the kept account's.
    const settings = await tx.record.findMany({
      where: { userId: { in: [intoId, fromId] }, entity: 'settings', id: 'me', deleted: false },
      select: { userId: true, data: true },
    });
    const intoSettings = settings.find((r) => r.userId === intoId)?.data;
    const fromSettings = settings.find((r) => r.userId === fromId)?.data;
    if (isObject(intoSettings) && isObject(fromSettings)) {
      const merged = JSON.stringify(mergeSettings(intoSettings, fromSettings));
      await tx.$executeRaw`
        UPDATE records SET data = ${merged}::jsonb, version = version + 1, seq = nextval('records_seq')
        WHERE user_id = ${intoId}::uuid AND entity = 'settings' AND id = 'me'`;
    }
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

    // Both in a group that has been deleted (a live one is refused above): the other account's place there goes
    // back to "not joined yet", so restoring the group never shows one person in two places.
    await tx.$executeRaw`
      UPDATE group_members m SET user_id = NULL, seq = nextval('group_seq'), updated_at = now()
      WHERE m.user_id = ${fromId}::uuid AND m.left_at IS NULL AND EXISTS (
        SELECT 1 FROM group_members o WHERE o.group_id = m.group_id AND o.user_id = ${intoId}::uuid AND o.left_at IS NULL)`;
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
