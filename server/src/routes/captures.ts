import { Router } from 'express';
import { z } from 'zod';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { captures, iosVersion, smsUnread } from '../lib/metrics.js';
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

/** The banks the app knows (`AccountKey` in the app), plus `other` (a bank or business it doesn't know) and
 *  `unknown` (no sender, and the text names no bank). A fixed list, so labels can't run away. */
export const smsBanks = ['hdfc', 'icici', 'sbi', 'axis', 'kotak', 'bob', 'pnb', 'canara', 'union', 'idfc', 'indusind', 'yes',
  'federal', 'au', 'rbl', 'idbi', 'indianBank', 'boi', 'central', 'hsbc', 'standardChartered', 'dbs', 'airtel', 'paytm', 'ippb',
  'amex', 'onecard', 'slice', 'uni', 'scapia', 'sbiCard', 'other', 'unknown'] as const;

/** Why the app couldn't read one (`AlertParser.UnreadReason`): no amount, no money-in or -out word, an empty
 *  message, or which "not a payment" check stopped it. */
export const unreadReasons = ['no_amount', 'no_direction', 'empty', 'failed', 'notice', 'mandate', 'otp', 'offer', 'loan_offer',
  'scam', 'reminder', 'shop', 'emi_conversion', 'hold'] as const;

/** Which word lists the phone read with: its own, the server's current PARSER_WORDS, or an older one. */
function wordsLabel(version: number): string {
  if (version === 0) return 'builtin';
  return version === config.PARSER_WORDS?.version ? 'current' : 'older';
}

/**
 * Bank SMS the app was handed and couldn't read, counted on the phone since it last said: by bank and why, and
 * the word lists' version. Never the message, an amount or a name. Counted for Grafana, not stored.
 */
capturesRouter.post('/unread', captureLimiter, (req, res) => {
  const { words, items } = body(req, z.object({
    words: z.number().int().min(0).default(0),
    items: z.array(z.object({
      bank: z.enum(smsBanks),
      reason: z.enum(unreadReasons),
      count: z.number().int().min(1).max(500),
    })).min(1).max(60),
  }));
  const label = wordsLabel(words);
  for (const { bank, reason, count } of items) smsUnread.inc({ bank, reason, words: label }, count);
  res.status(204).end();
});

/**
 * Sending an SMS in was removed: no SMS leaves the iPhone, not even by choice. App versions that still offer it get
 * this answer; the body isn't read, and nothing is kept or logged.
 */
capturesRouter.post('/report', (_req, res) => {
  res.status(410).json({ error: { code: 'gone', message: 'SMS stay on your iPhone, so they can no longer be sent.' } });
});
