import { Router } from 'express';
import { z } from 'zod';
import type { User } from '../generated/prisma/client.js';
import { prisma } from '../lib/db.js';
import { exchangeAppleCode, revokeAppleToken, verifyAppleToken } from '../lib/apple.js';
import { verifyGoogleToken } from '../lib/google.js';
import { mergeAccounts } from '../services/merge.js';
import { forgetSessions } from '../lib/sessionCache.js';
import { HttpError, notFound } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { normalisePhone } from '../lib/phone.js';
import { deletePrefix } from '../lib/s3.js';
import { seal, unseal } from '../lib/seal.js';
import { passOwnership } from '../services/groups.js';
import { checkOtp, requestOtp } from '../services/otp.js';
import { authLimiter } from '../middleware/rateLimit.js';
import { UPI_PATTERN } from './upi.js';
import { body } from '../lib/validate.js';
import { me } from '../middleware/auth.js';

export const meRouter = Router();

export const publicUser = (u: User) => ({
  id: u.id, phone: u.phone, name: u.name, upi: u.upi, gender: u.gender, birthYear: u.birthYear, email: u.email,
  hasApple: Boolean(u.appleSub), hasGoogle: Boolean(u.googleSub),
  /** No verified number on the account. A phone number is optional; the app can offer to add one, never require it. */
  needsPhone: !u.phone,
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
      UPDATE group_members SET upi = ${input.upi}, seq = nextval('group_seq'), updated_at = now()
      WHERE user_id = ${user.id}::uuid AND left_at IS NULL`;
  }
  res.json({ user: publicUser(user) });
});

// ---------------------------------------------------------------- phone number (optional)

/** Add (or change) your phone number: send a code to it first. */
meRouter.post('/phone/request', authLimiter, async (req, res) => {
  const { phone } = body(req, z.object({ phone: z.string() }));
  const normalised = normalisePhone(phone);
  const owner = await prisma.user.findUnique({ where: { phone: normalised }, select: { id: true } });
  if (owner && owner.id !== me(req)) throw phoneInUse();
  res.json(await requestOtp(normalised));
});

/** Confirm the code and put the number on your account (and in every group you're in). */
meRouter.post('/phone/verify', authLimiter, async (req, res) => {
  const input = body(req, z.object({ phone: z.string(), code: z.string().regex(/^\d{6}$/, 'Enter the 6-digit code') }));
  const phone = normalisePhone(input.phone);
  const owner = await prisma.user.findUnique({ where: { phone }, select: { id: true } });
  if (owner && owner.id !== me(req)) throw phoneInUse();
  await checkOtp(phone, input.code);
  const user = await prisma.user.update({ where: { id: me(req) }, data: { phone } });
  await prisma.$executeRaw`
    UPDATE group_members SET phone = ${phone}, seq = nextval('group_seq'), updated_at = now()
    WHERE user_id = ${user.id}::uuid AND left_at IS NULL`;
  res.json({ user: publicUser(user) });
});

// ---------------------------------------------------------------- link Sign in with Apple

/**
 * Attaches Sign in with Apple to the account you're signed in to (say you signed up with your number),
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
    if (!input.merge) throw inUse('apple_in_use', 'This Apple Account already has its own Veya Money account.');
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
    if (!input.merge) throw inUse('google_in_use', 'This Google account already has its own Veya Money account.');
    await mergeAccounts(me(req), owner.id);
  }
  const current = await prisma.user.findUniqueOrThrow({ where: { id: me(req) }, select: { email: true } });
  const user = await prisma.user.update({
    where: { id: me(req) },
    data: { googleSub: google.sub, ...(!current.email && google.email ? { email: google.email } : {}) },
  });
  res.json({ user: publicUser(user) });
});

/** Linking a sign-in that has its own account: the app can offer to merge (send the same token with `merge: true`). */
const inUse = (code: string, message: string) => new HttpError(409, code, message, { canMerge: true });

// TODO(account-merge): when the number is on another account (say they first signed up by phone on an
// old iPhone, then used Apple here), offer to merge the two instead of refusing.
const phoneInUse = () =>
  new HttpError(409, 'phone_in_use', 'This number is already on another Veya Money account. Sign in with your number instead.');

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
  await prisma.$transaction(async (tx) => {
    const owned = await tx.groupMember.findMany({ where: { userId, role: 'owner', leftAt: null }, select: { id: true, groupId: true } });
    for (const m of owned) await passOwnership(tx, m.groupId, m.id);
    await tx.$executeRaw`
      UPDATE group_members SET user_id = NULL, name = 'Deleted user', phone = NULL, upi = NULL, role = 'deleted',
        seq = nextval('group_seq'), updated_at = now()
      WHERE user_id = ${userId}::uuid`;
    await tx.user.delete({ where: { id: userId } });
  });
  await forgetSessions(sessions.map((s) => s.id));
  // After the account is gone, so a storage hiccup can't block deletion. Logged, not retried.
  await deletePrefix(`receipts/${userId}/`).catch((err) => logger.error({ err, userId }, 'deleting receipts failed'));
  res.json({ deleted: true });
});
