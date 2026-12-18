import type { NextFunction, Request, Response } from 'express';
import { prisma } from '../lib/db.js';
import { rememberSession, rememberedSession } from '../lib/sessionCache.js';
import { unauthorized } from '../lib/errors.js';
import { verifyAccessToken } from '../lib/tokens.js';

/**
 * Requires `Authorization: Bearer <access token>`. The token's session is checked too, so logging
 * out, deleting the account or a stolen-token lockout takes effect at once, not when the token expires.
 * A live session is remembered in Redis for a minute (`sessionCache`); ending one forgets it straight away.
 */
export async function requireAuth(req: Request, _res: Response, next: NextFunction) {
  const header = req.headers.authorization ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) return next(unauthorized());
  let claims: { userId: string; sessionId: string; rotation: number };
  try {
    claims = await verifyAccessToken(token);
  } catch {
    return next(unauthorized('Session expired'));
  }
  const known = await rememberedSession(claims.sessionId);
  if (!known || known.userId !== claims.userId || claims.rotation > known.rotation) {
    const session = await prisma.session.findUnique({ where: { id: claims.sessionId }, select: { userId: true, revokedAt: true, expiresAt: true } });
    if (!session || session.revokedAt || session.expiresAt < new Date() || session.userId !== claims.userId) {
      return next(unauthorized('Signed out. Sign in again.'));
    }
    // An access token from the latest refresh: the phone has that refresh's reply, so the refresh token before
    // it is retired for good (see POST /v1/auth/refresh). Until then that token can still be retried.
    if (claims.rotation) {
      await prisma.$executeRaw`
        UPDATE sessions SET confirmed_at = now()
        WHERE id = ${claims.sessionId}::uuid AND confirmed_at IS NULL AND rotated_at IS NOT NULL
          AND rotated_at <= to_timestamp(${claims.rotation / 1000 + 1})`.catch(() => undefined);
    }
    await rememberSession(claims.sessionId, session.userId, session.expiresAt, claims.rotation);
  }
  req.userId = claims.userId;
  req.sessionId = claims.sessionId;
  next();
}

/** The signed-in user's id (only call after requireAuth). */
export const me = (req: Request) => req.userId as string;
