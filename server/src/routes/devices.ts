import { Router } from 'express';
import { z } from 'zod';
import { config, isProd } from '../config.js';
import { prisma } from '../lib/db.js';
import { notFound } from '../lib/errors.js';
import { enqueuePush } from '../lib/queue.js';
import { body } from '../lib/validate.js';
import { me } from '../middleware/auth.js';

export const devicesRouter = Router();

/** Register this phone for push. A token moves to whoever signed in on it last. The app registers on every
 *  launch, so `updatedAt` says when the phone was last in use; `localReminders`: it reminds about bills itself. */
devicesRouter.post('/', async (req, res) => {
  const userId = me(req);
  const input = body(req, z.object({
    token: z.string().regex(/^[0-9a-fA-F]{32,200}$/, 'Not an APNs device token'),
    environment: z.enum(['sandbox', 'production']).default('sandbox'),
    localReminders: z.boolean().default(false),
  }));
  const fields = { userId, environment: input.environment, localReminders: input.localReminders };
  const device = await prisma.device.upsert({
    where: { token: input.token },
    create: { ...fields, token: input.token },
    update: fields,
  });
  res.status(201).json({ device: { id: device.id, environment: device.environment } });
});

/** Local dev only: sends yourself a push, to check the device and APNs set-up end to end. */
devicesRouter.post('/test', async (req, res) => {
  if (isProd) throw notFound('No such endpoint');
  const devices = await prisma.device.count({ where: { userId: me(req) } });
  await enqueuePush({ userIds: [me(req)], title: 'Test from Veya Money', body: 'Push notifications are working.', link: 'veyamoney://notifications' });
  res.json({ queued: true, devices, apns: Boolean(config.APNS_KEY_ID && config.APNS_TEAM_ID && (config.APNS_KEY || config.APNS_KEY_PATH)) });
});

devicesRouter.delete('/:token', async (req, res) => {
  await prisma.device.deleteMany({ where: { token: req.params.token, userId: me(req) } });
  res.json({ removed: true });
});
