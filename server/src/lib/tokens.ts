import { createHash, randomBytes } from 'node:crypto';
import { jwtVerify, SignJWT } from 'jose';
import { config } from '../config.js';

const secret = new TextEncoder().encode(config.JWT_SECRET);

/**
 * `rotation`: when the session's refresh token was last replaced (ms), for a token issued by that refresh. The
 * first request carrying it proves the phone received the reply, new refresh token included (see requireAuth).
 */
export async function signAccessToken(userId: string, sessionId: string, rotation = 0): Promise<string> {
  return new SignJWT({ sid: sessionId, ...(rotation ? { rot: rotation } : {}) })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject(userId)
    .setIssuedAt()
    .setIssuer('veyamoney-api')
    .setExpirationTime(`${config.ACCESS_TOKEN_TTL_SECONDS}s`)
    .sign(secret);
}

export async function verifyAccessToken(token: string): Promise<{ userId: string; sessionId: string; rotation: number }> {
  const { payload } = await jwtVerify(token, secret, { issuer: 'veyamoney-api' });
  return { userId: String(payload.sub), sessionId: String(payload.sid), rotation: Number(payload.rot) || 0 };
}

/** Whose access token this is, even if it expired in the last 60 days: for counting signed-in apps
 *  (`/v1/app/config`), never for access. Null when it isn't one of ours. */
export async function tokenUser(token: string): Promise<string | null> {
  try {
    const { payload } = await jwtVerify(token, secret, { issuer: 'veyamoney-api', clockTolerance: '60d' });
    return payload.sub ? String(payload.sub) : null;
  } catch {
    return null;
  }
}

export const newRefreshToken = () => randomBytes(48).toString('base64url');
export const sha256 = (value: string) => createHash('sha256').update(value).digest('hex');
