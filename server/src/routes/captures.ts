import { Router } from 'express';
import { z } from 'zod';
import { captures, iosVersion } from '../lib/metrics.js';
import { body } from '../lib/validate.js';
import { captureLimiter } from '../middleware/rateLimit.js';

export const capturesRouter = Router();

/**
 * The app says Shortcuts (an automation or the share sheet) handed it something: only which way, how many
 * times since it last said (an automation can finish before its request does), and the iOS version. Never the
 * message. Counted for Grafana, not stored.
 */
capturesRouter.post('/', captureLimiter, (req, res) => {
  const { channel, count } = body(req, z.object({
    channel: z.enum(['sms', 'email', 'screenshot']),
    count: z.number().int().min(1).max(500).default(1),
  }));
  captures.inc({ channel, ios: iosVersion(req) }, count);
  res.status(204).end();
});
