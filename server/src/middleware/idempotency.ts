import type { NextFunction, Request, Response } from 'express';
import { prisma } from '../lib/db.js';
import { badRequest } from '../lib/errors.js';

/**
 * With an `Idempotency-Key` header, the first response for that key is stored and replayed for
 * repeats, so a retry after a dropped connection can't apply a write twice. Keys live 24 hours.
 */
export async function idempotency(req: Request, res: Response, next: NextFunction) {
  const key = req.header('Idempotency-Key');
  if (!key || !req.userId || req.method === 'GET') return next();
  if (key.length > 200) return next(badRequest('Idempotency-Key is too long'));

  const saved = await prisma.idempotencyKey.findUnique({ where: { userId_key: { userId: req.userId, key } } });
  if (saved && Date.now() - saved.createdAt.getTime() < 24 * 3600_000) {
    if (saved.method !== req.method || saved.path !== req.originalUrl) {
      return next(badRequest('This Idempotency-Key was used for a different request'));
    }
    res.setHeader('Idempotent-Replay', 'true');
    return res.status(saved.status).json(saved.body);
  }

  const json = res.json.bind(res);
  res.json = (payload: unknown) => {
    if (res.statusCode < 500) {
      const body = JSON.parse(JSON.stringify(payload, (_k, v) => (typeof v === 'bigint' ? Number(v) : v)));
      void prisma.idempotencyKey
        .upsert({
          where: { userId_key: { userId: req.userId!, key } },
          create: { userId: req.userId!, key, method: req.method, path: req.originalUrl, status: res.statusCode, body },
          update: { method: req.method, path: req.originalUrl, status: res.statusCode, body, createdAt: new Date() },
        })
        .catch(() => undefined);
    }
    return json(payload);
  };
  next();
}
