import type { NextFunction, Request, Response } from 'express';
import { Prisma } from '../generated/prisma/client.js';
import { HttpError } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { reportError } from '../lib/sentry.js';

export function notFoundHandler(_req: Request, res: Response) {
  res.status(404).json({ error: { code: 'not_found', message: 'No such endpoint' } });
}

/** Every error leaves as { error: { code, message, details? } }. */
export function errorHandler(err: unknown, req: Request, res: Response, _next: NextFunction) {
  if (err instanceof HttpError) {
    return res.status(err.status).json({ error: { code: err.code, message: err.message, details: err.details } });
  }
  if (err instanceof Prisma.PrismaClientKnownRequestError) {
    if (err.code === 'P2002') return res.status(409).json({ error: { code: 'conflict', message: 'That already exists' } });
    if (err.code === 'P2025') return res.status(404).json({ error: { code: 'not_found', message: 'Not found' } });
  }
  // express.json's size limit: the app halves the batch and tries again, so it must not look like a crash.
  if (typeof err === 'object' && err !== null && (err as { type?: string }).type === 'entity.too.large') {
    return res.status(413).json({ error: { code: 'too_large', message: 'That is too much to save at once' } });
  }
  if (err instanceof SyntaxError && 'body' in (err as object)) {
    return res.status(400).json({ error: { code: 'bad_json', message: 'Body is not valid JSON' } });
  }
  logger.error({ err, path: req.path, requestId: req.id }, 'unhandled error');
  // Only the unexpected ones reach Sentry: everything above is a 4xx the app handles.
  reportError(err, req);
  res.status(500).json({ error: { code: 'internal', message: 'Something went wrong', requestId: req.id } });
}
