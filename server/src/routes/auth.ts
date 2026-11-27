import { Router } from 'express';
import { z } from 'zod';
import { config } from '../config.js';
import { exchangeAppleCode, verifyAppleToken } from '../lib/apple.js';
import { prisma } from '../lib/db.js';
import { unauthorized } from '../lib/errors.js';
import { verifyGoogleToken } from '../lib/google.js';
import { normalisePhone } from '../lib/phone.js';
import { seal } from '../lib/seal.js';
import { checkOtp, requestOtp } from '../services/otp.js';
import { newRefreshToken, sha256, signAccessToken } from '../lib/tokens.js';
import { body } from '../lib/validate.js';
import { me, requireAuth } from '../middleware/auth.js';
import { authLimiter } from '../middleware/rateLimit.js';
import { publicUser } from './me.js';

export const authRouter = Router();
authRouter.use(authLimiter);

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

// ---------------------------------------------------------------- phone OTP

authRouter.post('/otp/request', async (req, res) => {
  const { phone } = body(req, z.object({ phone: z.string() }));
  res.json(await requestOtp(normalisePhone(phone)));
});

authRouter.post('/otp/verify', async (req, res) => {
  const input = body(req, z.object({
    phone: z.string(),
    code: z.string().regex(/^\d{6}$/, 'Enter the 6-digit code'),
    name: z.string().trim().max(80).optional(),
    deviceName: z.string().max(80).optional(),
  }));
  const phone = normalisePhone(input.phone);
  await checkOtp(phone, input.code);
  const existing = await prisma.user.findUnique({ where: { phone } });
  const user = existing ?? await prisma.user.create({ data: { phone, name: input.name ?? '' } });
  res.json({ ...(await startSession(user.id, input.deviceName)), user: publicUser(user), isNew: !existing });
});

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

// TODO(link-accounts): someone who signed up by phone and later taps "Continue with Apple/Google" gets a
// second, empty account. Add POST /v1/me/link/apple and /v1/me/link/google (signed in) to attach the
// sign-in to the current account, and offer it from Settings.

// ---------------------------------------------------------------- Google

authRouter.post('/google', async (req, res) => {
  const input = body(req, z.object({
    idToken: z.string().min(20),
    deviceName: z.string().max(80).optional(),
  }));
  const google = await verifyGoogleToken(input.idToken);
  const existing = await prisma.user.findUnique({ where: { googleSub: google.sub } });
  const user = existing ?? await prisma.user.create({
    data: { googleSub: google.sub, name: google.name ?? '', email: google.email ?? null },
  });
  res.json({ ...(await startSession(user.id, input.deviceName)), user: publicUser(user), isNew: !existing });
});

// ---------------------------------------------------------------- tokens

/** Swaps a refresh token for a new pair. Reusing an old refresh token signs out every device. */
authRouter.post('/refresh', async (req, res) => {
  const { refreshToken } = body(req, z.object({ refreshToken: z.string().min(20) }));
  const session = await prisma.session.findUnique({ where: { refreshHash: sha256(refreshToken) } });
  if (!session) throw unauthorized();
  if (session.revokedAt) {
    // Someone is replaying an old token: assume it was stolen.
    await prisma.session.updateMany({ where: { userId: session.userId, revokedAt: null }, data: { revokedAt: new Date() } });
    throw unauthorized('Signed out for safety. Sign in again.');
  }
  if (session.expiresAt < new Date()) throw unauthorized('Session expired');

  const next = newRefreshToken();
  await prisma.session.update({
    where: { id: session.id },
    data: { refreshHash: sha256(next), expiresAt: new Date(Date.now() + refreshTtlMs()) },
  });
  // Keep the old hash around as revoked, so a replay is spotted.
  await prisma.session.create({
    data: { userId: session.userId, refreshHash: sha256(refreshToken), deviceName: session.deviceName, expiresAt: session.expiresAt, revokedAt: new Date() },
  });
  res.json({ accessToken: await signAccessToken(session.userId, session.id), refreshToken: next, expiresIn: config.ACCESS_TOKEN_TTL_SECONDS });
});

authRouter.post('/logout', requireAuth, async (req, res) => {
  const { deviceToken } = body(req, z.object({ deviceToken: z.string().optional() }).default({}));
  await prisma.session.updateMany({ where: { id: req.sessionId, userId: me(req) }, data: { revokedAt: new Date() } });
  if (deviceToken) await prisma.device.deleteMany({ where: { token: deviceToken, userId: me(req) } });
  res.json({ ok: true });
});
