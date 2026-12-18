import { Router } from 'express';
import { z } from 'zod';
import { config, isProd } from '../config.js';
import { exchangeAppleCode, verifyAppleToken } from '../lib/apple.js';
import { prisma } from '../lib/db.js';
import { demoPhone, seedDemo } from '../lib/demoSeed.js';
import { unauthorized } from '../lib/errors.js';
import { verifyGoogleToken } from '../lib/google.js';
import { logger } from '../lib/logger.js';
import { normalisePhone } from '../lib/phone.js';
import { seal, unseal } from '../lib/seal.js';
import { newRefreshToken, sha256, signAccessToken } from '../lib/tokens.js';
import { body } from '../lib/validate.js';
import { me, requireAuth } from '../middleware/auth.js';
import { authLimiter, refreshLimiter } from '../middleware/rateLimit.js';
import { forgetSessions } from '../lib/sessionCache.js';
import { publicUser } from './me.js';

export const authRouter = Router();
// Signing in is limited per address; renewing a session per refresh token (see `refreshLimiter`).
authRouter.use((req, res, next) => (req.path === '/refresh' ? refreshLimiter : authLimiter)(req, res, next));

const refreshTtlMs = () => config.REFRESH_TOKEN_TTL_DAYS * 24 * 3600_000;

/** A new session for this device: a short-lived access token and a rotating refresh token. */
async function startSession(userId: string, deviceName?: string) {
  const refreshToken = newRefreshToken();
  const session = await prisma.session.create({
    data: { userId, refreshHash: sha256(refreshToken), deviceName, expiresAt: new Date(Date.now() + refreshTtlMs()) },
  });
  return {
    accessToken: await signAccessToken(userId, session.id),
    refreshToken,
    expiresIn: config.ACCESS_TOKEN_TTL_SECONDS,
  };
}

// ---------------------------------------------------------------- development sign-in

/**
 * Development and tests only: signs in as the account with this phone number (made if there isn't one),
 * or as the seeded demo account when no number is sent. There is no check at all, so it doesn't exist in
 * production (never registered there) or when `DEV_SIGN_IN=false`: it answers like any unknown route.
 */
const devSignInOn = () => config.NODE_ENV !== 'production' && config.DEV_SIGN_IN;

if (!isProd) {
  authRouter.post('/dev', async (req, res, next) => {
    if (!devSignInOn()) return next();
    const input = body(req, z.object({
      phone: z.string().optional(),
      name: z.string().trim().max(80).optional(),
      deviceName: z.string().max(80).optional(),
    }).default({}));
    const phone = input.phone ? normalisePhone(input.phone) : demoPhone();
    // The demo account comes from prisma/seed-data.json; seed it if the database doesn't have it yet.
    if (!input.phone && !(await prisma.user.findUnique({ where: { phone }, select: { id: true } }))) await seedDemo(false);
    const existing = await prisma.user.findUnique({ where: { phone } });
    const user = existing ?? await prisma.user.create({ data: { phone, name: input.name ?? '' } });
    logger.info({ userId: user.id, isNew: !existing }, 'development sign-in');
    res.json({ ...(await startSession(user.id, input.deviceName)), user: publicUser(user), isNew: !existing });
  });
}

// ---------------------------------------------------------------- Sign in with Apple

/**
 * The app sends Apple's identity token, the raw nonce it hashed into the request, and the one-time
 * authorization code. The code is swapped for Apple's refresh token so it can be revoked on delete.
 */
authRouter.post('/apple', async (req, res) => {
  const input = body(req, z.object({
    identityToken: z.string().min(20),
    authorizationCode: z.string().min(10).optional(),
    nonce: z.string().min(8).max(200).optional(),
    /** Apple only sends the name the first time; the app passes it along. */
    name: z.string().trim().max(80).optional(),
    deviceName: z.string().max(80).optional(),
  }));
  const apple = await verifyAppleToken(input.identityToken, input.nonce);
  const refresh = input.authorizationCode ? await exchangeAppleCode(input.authorizationCode) : null;
  const existing = await prisma.user.findUnique({ where: { appleSub: apple.sub } });
  const keep = { ...(apple.email ? { email: apple.email } : {}), ...(refresh ? { appleRefreshToken: seal(refresh) } : {}) };
  const user = existing
    ? (Object.keys(keep).length ? await prisma.user.update({ where: { id: existing.id }, data: keep }) : existing)
    : await prisma.user.create({ data: { appleSub: apple.sub, name: input.name ?? '', ...keep } });
  res.json({ ...(await startSession(user.id, input.deviceName)), user: publicUser(user), isNew: !existing });
});

// Someone who signed up one way links the other from Edit profile (POST /v1/me/link/apple and
// /v1/me/link/google), so either button opens the same account.

// ---------------------------------------------------------------- Google

authRouter.post('/google', async (req, res) => {
  const input = body(req, z.object({
    idToken: z.string().min(20),
    nonce: z.string().min(8).max(200).optional(),
    deviceName: z.string().max(80).optional(),
  }));
  const google = await verifyGoogleToken(input.idToken, input.nonce);
  const existing = await prisma.user.findUnique({ where: { googleSub: google.sub } });
  const user = existing ?? await prisma.user.create({
    data: { googleSub: google.sub, name: google.name ?? '', email: google.email ?? null },
  });
  res.json({ ...(await startSession(user.id, input.deviceName)), user: publicUser(user), isNew: !existing });
});

// ---------------------------------------------------------------- tokens

/** Whether the token before the current one may be taken again: it was replaced only moments ago. */
export function withinReuseGrace(rotatedAt: Date | null, now = new Date()): boolean {
  return rotatedAt !== null && now.getTime() - rotatedAt.getTime() <= config.REFRESH_REUSE_GRACE_SECONDS * 1000;
}

/**
 * Swaps a refresh token for a new pair. Reusing an old refresh token signs out every device, except the one
 * just replaced, while the phone may not have its replacement: a phone whose reply was lost (iOS suspended
 * the app, the connection dropped) sends the same token again, perhaps hours later. It gets back the refresh
 * token that rotation issued, unchanged, so a retry mints nothing new and the row's current token stays the
 * only live one. The replacement counts as received once an access token from that refresh is used
 * (`confirmed_at`, set in requireAuth); from then the old token is good only for the short grace period.
 */
authRouter.post('/refresh', async (req, res) => {
  const { refreshToken } = body(req, z.object({ refreshToken: z.string().min(20) }));
  const hash = sha256(refreshToken);
  const session = await prisma.session.findFirst({ where: { OR: [{ refreshHash: hash }, { previousHash: hash }] } });
  if (!session) throw unauthorized();
  const [state] = await prisma.$queryRaw<{ confirmed_at: Date | null }[]>`SELECT confirmed_at FROM sessions WHERE id = ${session.id}::uuid`;
  const received = Boolean(state?.confirmed_at);
  const issued = !session.revokedAt && session.previousHash === hash && session.graceRefresh && (!received || withinReuseGrace(session.rotatedAt))
    ? unseal(session.graceRefresh) : null;
  const retry = issued !== null && sha256(issued) === session.refreshHash;
  // The token before the current one (past the grace period), or a session that was ended: someone is
  // replaying an old token, so assume it was stolen and sign out every device.
  if (session.revokedAt || (session.previousHash === hash && !retry)) {
    const live = await prisma.session.findMany({ where: { userId: session.userId, revokedAt: null }, select: { id: true } });
    await prisma.session.updateMany({ where: { userId: session.userId, revokedAt: null }, data: { revokedAt: new Date() } });
    await forgetSessions(live.map((s) => s.id));
    // No phone is signed in to this account any more, so none of them gets its pushes.
    await prisma.device.deleteMany({ where: { userId: session.userId } });
    throw unauthorized('Signed out for safety. Sign in again.');
  }
  if (session.expiresAt < new Date()) throw unauthorized('Session expired');
  if (retry) {
    logger.info({ sessionId: session.id }, 'refresh token retried');
    const rotation = session.rotatedAt?.getTime() ?? 0;
    res.json({ accessToken: await signAccessToken(session.userId, session.id, rotation), refreshToken: issued, expiresIn: config.ACCESS_TOKEN_TTL_SECONDS });
    return;
  }

  // Rotate on the same row; the old hash stays as `previousHash` so a replay of it is spotted.
  const next = newRefreshToken();
  const rotatedAt = new Date();
  await prisma.$transaction([
    prisma.session.update({
      where: { id: session.id },
      data: {
        refreshHash: sha256(next), previousHash: hash, expiresAt: new Date(Date.now() + refreshTtlMs()),
        rotatedAt, graceRefresh: seal(next),
      },
    }),
    prisma.$executeRaw`UPDATE sessions SET confirmed_at = NULL WHERE id = ${session.id}::uuid`,
  ]);
  res.json({ accessToken: await signAccessToken(session.userId, session.id, rotatedAt.getTime()), refreshToken: next, expiresIn: config.ACCESS_TOKEN_TTL_SECONDS });
});

authRouter.post('/logout', requireAuth, async (req, res) => {
  const { deviceToken } = body(req, z.object({ deviceToken: z.string().optional() }).default({}));
  await prisma.session.updateMany({ where: { id: req.sessionId, userId: me(req) }, data: { revokedAt: new Date() } });
  await forgetSessions([req.sessionId!]);
  if (deviceToken) await prisma.device.deleteMany({ where: { token: deviceToken, userId: me(req) } });
  res.json({ ok: true });
});
