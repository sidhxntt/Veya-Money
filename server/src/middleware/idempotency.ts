import type { NextFunction, Request, Response } from 'express';
import { prisma } from '../lib/db.js';
import { badRequest, conflict } from '../lib/errors.js';

/**
 * With an `Idempotency-Key` header, the first response for that key is stored and replayed for
 * repeats, so a retry after a dropped connection can't apply a write twice. Keys live 24 hours.
 */
export async function idempotency(req: Request, res: Response, next: NextFunction) {
  const key = req.header('Idempotency-Key');
  if (!key || !req.userId || req.method === 'GET') return next();
  if (key.length > 200) return next(badRequest('Idempotency-Key is too long'));
  const userId = req.userId;

  // Claim the key first (status 0 = still running), so two copies arriving together can't both run.
  const claim = () => prisma.$queryRaw<{ key: string }[]>`
    INSERT INTO idempotency_keys (user_id, key, method, path, status, body)
    VALUES (${userId}::uuid, ${key}, ${req.method}, ${req.originalUrl}, 0, 'null'::jsonb)
    ON CONFLICT (user_id, key) DO NOTHING RETURNING key`;
  if ((await claim()).length === 0) {
    const saved = await prisma.idempotencyKey.findUnique({ where: { userId_key: { userId, key } } });
    if (saved && Date.now() - saved.createdAt.getTime() >= 24 * 3600_000) {
      // An old key used again: a new request.
      await prisma.idempotencyKey.delete({ where: { userId_key: { userId, key } } }).catch(() => undefined);
      if ((await claim()).length === 0) return next(conflict('That change is still being saved. Try again in a moment.'));
    } else if (saved) {
      if (saved.method !== req.method || saved.path !== req.originalUrl) {
        return next(badRequest('This Idempotency-Key was used for a different request'));
      }
      if (saved.status === 0) return next(conflict('That change is still being saved. Try again in a moment.'));
      res.setHeader('Idempotent-Replay', 'true');
      return res.status(saved.status).json(saved.body);
    }
  }

  // Store the reply for repeats; a server error frees the key so a retry runs again.
  let settled = false;
  const json = res.json.bind(res);
  res.json = (payload: unknown) => {
    settled = true;
    if (res.statusCode < 500) {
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
