import { redis } from './queue.js';

/**
 * Remembers for a minute that a session is live, so most requests skip the sessions table. Anything that
 * ends a session (log out, a replayed token, deleting or merging the account) calls `forgetSessions` so it
 * takes effect at once. Without Redis (tests) every request reads the table, as before.
 */
const TTL_SECONDS = 60;
const key = (sessionId: string) => `session:${sessionId}`;

/**
 * The user a live session belongs to, if it's remembered and not past its expiry, and the newest refresh
 * (`rotation`) an access token of it has been seen from.
 */
export async function rememberedSession(sessionId: string): Promise<{ userId: string; rotation: number } | null> {
  if (!redis) return null;
  const value = await redis.get(key(sessionId)).catch(() => null);
  if (!value) return null;
  const [userId, expires, rotation] = value.split('|');
  return userId && Number(expires) > Date.now() ? { userId, rotation: Number(rotation) || 0 } : null;
}

export async function rememberSession(sessionId: string, userId: string, expiresAt: Date, rotation = 0): Promise<void> {
  if (!redis) return;
  await redis.set(key(sessionId), `${userId}|${expiresAt.getTime()}|${rotation}`, 'EX', TTL_SECONDS).catch(() => undefined);
}

export async function forgetSessions(sessionIds: string[]): Promise<void> {
  if (!redis || sessionIds.length === 0) return;
  await redis.del(...sessionIds.map(key)).catch(() => undefined);
}
