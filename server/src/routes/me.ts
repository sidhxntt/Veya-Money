import { Router } from 'express';
import { z } from 'zod';
import type { User } from '../generated/prisma/client.js';
import { prisma } from '../lib/db.js';
import { exchangeAppleCode, revokeAppleToken, verifyAppleToken } from '../lib/apple.js';
import { verifyGoogleToken } from '../lib/google.js';
import { mergeAccounts, mergePreview, type MergePreview } from '../services/merge.js';
import { forgetSessions } from '../lib/sessionCache.js';
import { HttpError, notFound } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { deleteKeys, deletePrefix } from '../lib/s3.js';
import { seal, unseal } from '../lib/seal.js';
import { passOwnership } from '../services/groups.js';
import { authLimiter } from '../middleware/rateLimit.js';
import { UPI_PATTERN } from './upi.js';
import { body } from '../lib/validate.js';
import { me } from '../middleware/auth.js';

export const meRouter = Router();

export const publicUser = (u: User) => ({
  id: u.id, phone: u.phone, name: u.name, upi: u.upi, gender: u.gender, birthYear: u.birthYear, email: u.email,
  hasApple: Boolean(u.appleSub), hasGoogle: Boolean(u.googleSub),
  createdAt: u.createdAt,
});

meRouter.get('/', async (req, res) => {
  const user = await prisma.user.findUnique({ where: { id: me(req) } });
  if (!user) throw notFound('Account not found');
  res.json({ user: publicUser(user) });
});

meRouter.patch('/', async (req, res) => {
  const input = body(req, z.object({
    name: z.string().trim().min(1).max(80).optional(),
    upi: z.string().trim().regex(UPI_PATTERN, 'Enter a UPI ID like name@okhdfc').nullable().optional(),
    gender: z.enum(['female', 'male', 'nonbinary', 'unspecified']).optional(),
    /** Ages 16 to 90, as a birth year; null clears it. */
    birthYear: z.number().int()
      .refine((y) => { const age = new Date().getUTCFullYear() - y; return age >= 16 && age <= 90; }, 'Age must be between 16 and 90')
      .nullable().optional(),
  }));
  const user = await prisma.user.update({ where: { id: me(req) }, data: input });
  // Keep your name and UPI the same in every group you've joined.
  if (input.name !== undefined) {
    await prisma.$executeRaw`
      UPDATE group_members SET name = ${input.name}, seq = nextval('group_seq'), updated_at = now()
      WHERE user_id = ${user.id}::uuid AND left_at IS NULL`;
  }
  if (input.upi !== undefined) {
    await prisma.$executeRaw`
      UPDATE group_members SET upi = ${input.upi}, contact_changed_by = NULL, contact_changed_at = NULL, seq = nextval('group_seq'), updated_at = now(),
        upi_set_by = CASE WHEN ${input.upi}::text IS NULL THEN NULL ELSE ${user.id}::uuid END,
        upi_set_at = CASE WHEN ${input.upi}::text IS NULL THEN NULL ELSE now() END
      WHERE user_id = ${user.id}::uuid AND left_at IS NULL`;
  }
  res.json({ user: publicUser(user) });
});

// ---------------------------------------------------------------- link Sign in with Apple

/**
 * Attaches Sign in with Apple to the account you're signed in to (say you signed up with Google),
 * so "Continue with Apple" opens this account instead of making a second, empty one.
 */
meRouter.post('/link/apple', authLimiter, async (req, res) => {
  const input = body(req, z.object({
    identityToken: z.string().min(20),
    authorizationCode: z.string().min(10).optional(),
    nonce: z.string().min(8).max(200).optional(),
    /** The Apple Account already has its own account: merge that one into this one (see mergeAccounts). */
    merge: z.boolean().optional(),
  }));
  const apple = await verifyAppleToken(input.identityToken, input.nonce);
  const owner = await prisma.user.findUnique({ where: { appleSub: apple.sub }, select: { id: true } });
  if (owner && owner.id !== me(req)) {
    if (!input.merge) throw inUse('apple_in_use', 'This Apple Account already has its own Veya Money account.', await mergePreview(me(req), owner.id));
    await mergeAccounts(me(req), owner.id);
  }
  const refresh = input.authorizationCode ? await exchangeAppleCode(input.authorizationCode) : null;
  const user = await prisma.user.update({
    where: { id: me(req) },
    data: { appleSub: apple.sub, ...(apple.email ? { email: apple.email } : {}), ...(refresh ? { appleRefreshToken: seal(refresh) } : {}) },
  });
  res.json({ user: publicUser(user) });
});

/** The same for Google: "Continue with Google" then opens this account. */
meRouter.post('/link/google', authLimiter, async (req, res) => {
  const input = body(req, z.object({
    idToken: z.string().min(20),
    nonce: z.string().min(8).max(200).optional(),
    merge: z.boolean().optional(),
  }));
  const google = await verifyGoogleToken(input.idToken, input.nonce);
  const owner = await prisma.user.findUnique({ where: { googleSub: google.sub }, select: { id: true } });
  if (owner && owner.id !== me(req)) {
    if (!input.merge) throw inUse('google_in_use', 'This Google account already has its own Veya Money account.', await mergePreview(me(req), owner.id));
    await mergeAccounts(me(req), owner.id);
  }
  const current = await prisma.user.findUniqueOrThrow({ where: { id: me(req) }, select: { email: true } });
  const user = await prisma.user.update({
    where: { id: me(req) },
    data: { googleSub: google.sub, ...(!current.email && google.email ? { email: google.email } : {}) },
  });
  res.json({ user: publicUser(user) });
});

/**
 * Linking a sign-in that has its own account: the app can offer to merge (send the same token with `merge: true`).
 * `preview` says what the merge would bring over, show twice or drop (AC6), for the app to say before asking.
 */
const inUse = (code: string, message: string, preview: MergePreview) => new HttpError(409, code, message, { canMerge: true, preview });

// ---------------------------------------------------------------- delete

/**
 * Deletes the account. Personal data, sessions, devices and receipt photos go with it. In groups, your
 * member row is kept (other people's balances depend on it) but your name, phone and UPI are wiped.
 */
meRouter.delete('/', async (req, res) => {
  const userId = me(req);
  // Sign in with Apple must be revoked on deletion (App Store rule 5.1.1(v)).
  const account = await prisma.user.findUnique({ where: { id: userId }, select: { appleRefreshToken: true } });
  const appleToken = account?.appleRefreshToken ? unseal(account.appleRefreshToken) : null;
  if (appleToken) await revokeAppleToken(appleToken);
  const sessions = await prisma.session.findMany({ where: { userId }, select: { id: true } });
  const orphanReceipts: string[] = [];
  await prisma.$transaction(async (tx) => {
    const owned = await tx.groupMember.findMany({ where: { userId, role: 'owner', leftAt: null }, select: { id: true, groupId: true } });
    for (const m of owned) await passOwnership(tx, m.groupId, m.id);
    const groupIds = (await tx.groupMember.findMany({ where: { userId }, select: { groupId: true }, distinct: ['groupId'] })).map((m) => m.groupId);
    // A place with nothing owed is closed (it has left), so it can't be put in new expenses; one with a balance
    // stays open until someone settles it.
    await tx.$executeRaw`
      UPDATE group_members SET user_id = NULL, name = 'Deleted user', phone = NULL, upi = NULL, upi_set_by = NULL, upi_set_at = NULL, role = 'deleted',
        left_at = CASE WHEN net = 0 AND left_at IS NULL THEN now() ELSE left_at END,
        seq = nextval('group_seq'), updated_at = now()
      WHERE user_id = ${userId}::uuid`;
    // Their receipt photos are deleted below: expenses stop pointing at them, so nobody is shown a broken photo.
    await tx.$executeRaw`
      UPDATE expenses SET receipt_key = NULL, version = version + 1, seq = nextval('group_seq'), updated_at = now()
      WHERE receipt_key LIKE ${`receipts/${userId}/%`}`;
    // Links they made for one named person stop working with the account.
    await tx.invite.deleteMany({ where: { createdBy: userId, memberId: { not: null } } });
    // A group nobody with the app is left in, and nobody can still join: nothing can ever open it again, so it
    // goes, with the names and numbers typed into it.
    const orphans = await tx.group.findMany({
      where: {
        id: { in: groupIds },
        members: { none: { userId: { not: null }, leftAt: null } },
        invites: { none: { expiresAt: { gt: new Date() } } },
      },
      select: { id: true, expenses: { where: { receiptKey: { not: null } }, select: { receiptKey: true } } },
    });
    orphanReceipts.push(...orphans.flatMap((g) => g.expenses.flatMap((e) => (e.receiptKey ? [e.receiptKey] : []))));
    if (orphans.length) await tx.group.deleteMany({ where: { id: { in: orphans.map((g) => g.id) } } });
    await tx.user.delete({ where: { id: userId } });
  });
  await deleteKeys(orphanReceipts).catch((err) => logger.error({ err, userId }, 'deleting receipts of emptied groups failed'));
  await forgetSessions(sessions.map((s) => s.id));
  // After the account is gone, so a storage hiccup can't block deletion. Logged, not retried.
  await deletePrefix(`receipts/${userId}/`).catch((err) => logger.error({ err, userId }, 'deleting receipts failed'));
  res.json({ deleted: true });
});
