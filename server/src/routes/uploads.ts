import { randomUUID } from 'node:crypto';
import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/db.js';
import { forbidden } from '../lib/errors.js';
import { downloadUrl, uploadUrl } from '../lib/s3.js';
import { body, query } from '../lib/validate.js';
import { me } from '../middleware/auth.js';

export const uploadsRouter = Router();

const TYPES = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/heic': 'heic', 'application/pdf': 'pdf' } as const;
/** Largest receipt we take: 10 MB. */
export const MAX_UPLOAD_BYTES = 10 * 1024 * 1024;

/**
 * Get a one-time URL to PUT a receipt photo to. Send the file's exact size in bytes: the URL only
 * accepts a file of that size. Save the returned key on the expense or txn.
 */
uploadsRouter.post('/', async (req, res) => {
  const userId = me(req);
  const { contentType, size } = body(req, z.object({
    contentType: z.enum(Object.keys(TYPES) as [keyof typeof TYPES]),
    size: z.number().int().min(1).max(MAX_UPLOAD_BYTES, 'Receipts can be up to 10 MB'),
  }));
  const key = `receipts/${userId}/${randomUUID()}.${TYPES[contentType]}`;
  res.status(201).json({
    key, size, uploadUrl: await uploadUrl(key, contentType, size), method: 'PUT', headers: { 'Content-Type': contentType }, expiresIn: 300,
  });
});

/** A short-lived link to view a receipt: yours, or one on an expense in a group you're in. */
uploadsRouter.get('/url', async (req, res) => {
  const userId = me(req);
  const { key } = query(req, z.object({ key: z.string().regex(/^receipts\/[0-9a-f-]{36}\/[0-9a-f-]{36}\.\w{3,4}$/) }));
  if (!key.startsWith(`receipts/${userId}/`)) {
    const shared = await prisma.expense.findFirst({
      where: { receiptKey: key, deleted: false, group: { deleted: false, members: { some: { userId, leftAt: null } } } },
      select: { id: true },
    });
    if (!shared) throw forbidden("You can't see this receipt");
  }
  res.json({ url: await downloadUrl(key), expiresIn: 3600 });
});
