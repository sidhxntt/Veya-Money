import { createHash } from 'node:crypto';
import type { NextFunction, Request, Response } from 'express';
import { prisma } from '../lib/db.js';
import { badRequest, HttpError } from '../lib/errors.js';

/** How long a key may sit at "still running" before a retry takes it over (the server was restarted mid-request). */
const STUCK_MS = 60_000;
const stillSaving = () => new HttpError(409, 'still_saving', 'That change is still being saved. Try again in a moment.');
const otherRequest = () => new HttpError(422, 'idempotency_mismatch', 'This Idempotency-Key was used for a different request');

/** OP5: what the request carried, so the same key with a different body isn't answered with the first one's reply. */
export const bodyHash = (body: unknown) => createHash('sha256').update(JSON.stringify(body ?? null)).digest('hex');

/**
 * With an `Idempotency-Key` header, the first response for that key is stored and replayed for
 * repeats, so a retry after a dropped connection can't apply a write twice. Keys live 24 hours.
 */
export async function idempotency(req: Request, res: Response, next: NextFunction) {
  const key = req.header('Idempotency-Key');
  if (!key || !req.userId || req.method === 'GET') return next();
  if (key.length > 200) return next(badRequest('Idempotency-Key is too long'));
  const userId = req.userId;
  const hash = bodyHash(req.body);

  // Claim the key first (status 0 = still running), so two copies arriving together can't both run.
  const claim = () => prisma.$queryRaw<{ key: string }[]>`
    INSERT INTO idempotency_keys (user_id, key, method, path, status, body, body_hash)
    VALUES (${userId}::uuid, ${key}, ${req.method}, ${req.originalUrl}, 0, 'null'::jsonb, ${hash})
    ON CONFLICT (user_id, key) DO NOTHING RETURNING key`;
  if ((await claim()).length === 0) {
    const saved = await prisma.idempotencyKey.findUnique({ where: { userId_key: { userId, key } } });
    const age = saved ? Date.now() - saved.createdAt.getTime() : 0;
    if (saved && (age >= 24 * 3600_000 || (saved.status === 0 && age >= STUCK_MS))) {
      // An old key used again, or one a restart left at "still running": a new request.
      await prisma.idempotencyKey.delete({ where: { userId_key: { userId, key } } }).catch(() => undefined);
      if ((await claim()).length === 0) return next(stillSaving());
    } else if (saved) {
      if (saved.method !== req.method || saved.path !== req.originalUrl) {
        return next(badRequest('This Idempotency-Key was used for a different request'));
      }
      // The same key with another body: a client bug, never a retry. Replaying the first answer would say the
      // second write was saved when it wasn't. (Keys stored before the hash have none, and replay as before.)
      if (saved.bodyHash && saved.bodyHash !== hash) return next(otherRequest());
      if (saved.status === 0) return next(stillSaving());
      res.setHeader('Idempotent-Replay', 'true');
      return res.status(saved.status).json(saved.body);
    }
  }

  // Store the reply for repeats; a server error frees the key so a retry runs again.
  let settled = false;
  const json = res.json.bind(res);
  res.json = (payload: unknown) => {
    settled = true;
    // "Too many tries" passes with time, so it is never the stored answer.
    if (res.statusCode < 500 && res.statusCode !== 429) {
      const body = JSON.parse(JSON.stringify(payload, (_k, v) => (typeof v === 'bigint' ? Number(v) : v)));
      void prisma.idempotencyKey
        .update({ where: { userId_key: { userId, key } }, data: { status: res.statusCode, body } })
        .catch(() => undefined);
    } else {
      void prisma.idempotencyKey.delete({ where: { userId_key: { userId, key } } }).catch(() => undefined);
    }
    return json(payload);
  };
  // A reply that isn't JSON (or a dropped connection) frees the key too.
  res.on('close', () => {
    if (!settled) void prisma.idempotencyKey.delete({ where: { userId_key: { userId, key } } }).catch(() => undefined);
  });
  next();
}
