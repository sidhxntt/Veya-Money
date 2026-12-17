import { Router } from 'express';
import { z } from 'zod';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { captures, iosVersion, smsReports, smsUnread } from '../lib/metrics.js';
import { body } from '../lib/validate.js';
import { captureLimiter, smsReportLimiter } from '../middleware/rateLimit.js';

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

/** What was wrong with an SMS someone sends in. */
export const reportProblems = ['missed', 'amount', 'direction', 'name', 'kind', 'date', 'other'] as const;

/**
 * One SMS someone chose to send because it was read wrong (or not at all): the text with every digit already
 * replaced on the phone, the bank, what was wrong, and the word lists and app version it was read with. The
 * person saw exactly this before tapping Send. Kept apart from their account (no user id), for 90 days, for
 * fixing the reader; read with /admin/sms-reports.
 */
capturesRouter.post('/report', smsReportLimiter, async (req, res) => {
  const report = body(req, z.object({
    // Digits are masked on the phone; one that slips through is refused rather than kept.
    text: z.string().trim().min(1).max(1200).refine((t) => !/\p{Nd}/u.test(t), 'Digits must be masked'),
    bank: z.enum(smsBanks).default('unknown'),
    problem: z.enum(reportProblems),
    words: z.number().int().min(0).default(0),
  }));
  const appVersion = /^\d+(\.\d+){0,2}$/.exec(req.header('x-app-version') ?? '')?.[0] ?? null;
  await prisma.smsReport.create({
    data: { text: report.text, bank: report.bank, problem: report.problem, words: report.words, appVersion },
  });
  smsReports.inc({ bank: report.bank, problem: report.problem });
  res.status(204).end();
});
