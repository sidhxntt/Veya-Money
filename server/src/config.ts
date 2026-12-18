import 'dotenv/config';
import { z } from 'zod';
import { slowParserList } from './lib/parserCheck.js';

const bool = z.enum(['true', 'false', '1', '0']).transform((v) => v === 'true' || v === '1');

/** SHORTCUT_GUIDES (below): JSON, checked so a typo fails at start-up rather than in the app. */
export const shortcutGuides = z.string()
  .transform((text, ctx) => {
    try { return JSON.parse(text) as unknown; } catch {
      ctx.addIssue({ code: 'custom', message: 'SHORTCUT_GUIDES must be JSON' });
      return z.NEVER;
    }
  })
  .pipe(z.partialRecord(z.enum(['smsRs', 'smsINR', 'smsAccount', 'smsRupee', 'email', 'screenshot']), z.strictObject({
    link: z.string().regex(/^https:\/\/www\.icloud\.com\/shortcuts\/[0-9a-f]{32}$/, 'An iCloud shortcut link').nullable().optional(),
    maxIOS: z.number().int().min(18).max(99).optional(),
    note: z.string().max(240).optional(),
    name: z.string().min(1).max(80).optional(),
  })));

/** The bank SMS reader's word lists the server can change (`AlertWords.List` in the app). */
export const parserWordLists = ['debit', 'credit', 'done', 'failed', 'notice', 'offer', 'reminder', 'order', 'hold', 'biller',
  'salary', 'fee', 'investment', 'atm'] as const;

/** A pattern the app will compile: a regular expression, short enough to stay cheap. */
const wordPattern = z.string().min(1).max(4000).refine((p) => {
  try { new RegExp(p, 'iu'); return true; } catch { return false; }
}, 'Not a regular expression');

/** PARSER_WORDS (below): JSON, checked so a typo fails at start-up rather than in the app. */
export const parserWords = z.string()
  .transform((text, ctx) => {
    try { return JSON.parse(text) as unknown; } catch {
      ctx.addIssue({ code: 'custom', message: 'PARSER_WORDS must be JSON' });
      return z.NEVER;
    }
  })
  .pipe(z.strictObject({
    version: z.number().int().min(1).max(1_000_000),
    /** Only apps whose own lists are this version or older take the `pattern` replacements (adds always apply). */
    maxBuiltIn: z.number().int().min(1).optional(),
    lists: z.partialRecord(z.enum(parserWordLists), z.strictObject({
      add: z.array(wordPattern).max(40).optional(),
      pattern: wordPattern.optional(),
    })),
  }))
  // Run over a set of sample SMS with a time limit before it's accepted (OP4): a list that backtracks for ages stops
  // the server starting, rather than reaching every phone.
  .superRefine((words, ctx) => {
    const slow = slowParserList(words);
    if (slow) ctx.addIssue({ code: 'custom', message: `PARSER_WORDS: the ${slow} list takes too long on the sample SMS` });
  });

const schema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().default(3000),
  LOG_LEVEL: z.string().default('info'),
  /** Readable log lines in development. Off (one JSON object per line) in production, and for Loki (`make observe`). */
  LOG_PRETTY: bool.default(true),
  /**
   * Also send logs straight to Grafana Cloud Loki (where no log collector can read the container's output,
   * e.g. Railway): its base URL (https://logs-prod-xxx.grafana.net), instance id and an access policy token
   * with logs:write. Off unless all three are set.
   */
  LOKI_URL: z.string().url().optional(),
  LOKI_USER: z.string().optional(),
  LOKI_TOKEN: z.string().optional(),
  /** Browser origins allowed to call the API, comma-separated. Empty: none (the app is native and needs no CORS). */
  CORS_ORIGIN: z.string().default(''),

  DATABASE_URL: z.string().url(),
  /** Connections each process keeps to Postgres (the API and the worker each have their own pool). */
  DB_POOL_SIZE: z.coerce.number().int().min(1).max(100).default(10),
  /** Optional: without Redis, push and reminders are skipped (fine for tests). */
  REDIS_URL: z.string().url().optional(),

  JWT_SECRET: z.string().min(32, 'JWT_SECRET must be at least 32 characters'),
  /**
   * The key for secrets kept at rest (Apple's refresh token, the previous refresh token): its own, so changing
   * JWT_SECRET (which signs everyone out) never leaves them unreadable. Unset, it's derived from JWT_SECRET as before.
   */
  SEAL_KEY: z.string().min(32, 'SEAL_KEY must be at least 32 characters').optional(),
  ACCESS_TOKEN_TTL_SECONDS: z.coerce.number().default(15 * 60),
  REFRESH_TOKEN_TTL_DAYS: z.coerce.number().default(60),
  /** How long after a rotation the previous refresh token is still taken (a retry after a lost reply). */
  REFRESH_REUSE_GRACE_SECONDS: z.coerce.number().int().min(0).max(600).default(300),

  /**
   * `POST /v1/auth/dev`: sign in as a phone number (or the demo account) with no check at all, for the
   * simulator and the tests. Defaults to on outside production and off in production, where it's refused.
   */
  DEV_SIGN_IN: bool.optional(),

  APPLE_BUNDLE_ID: z.string().default('in.veyastudio.veyamoney'),
  /** Your Apple Developer team id. Used for Sign in with Apple's client secret and the app-links file. */
  APPLE_TEAM_ID: z.string().optional(),
  /** A "Sign in with Apple" key (.p8): lets the server swap Apple's one-time code and revoke on delete. */
  APPLE_SIGNIN_KEY_ID: z.string().optional(),
  APPLE_SIGNIN_KEY: z.string().optional(),
  APPLE_SIGNIN_KEY_PATH: z.string().optional(),
  /** Require the hashed nonce on Apple sign-in (the app always sends one). */
  APPLE_REQUIRE_NONCE: bool.default(true),

  /** Google OAuth client ids allowed to sign in (the iOS client id), comma-separated. */
  GOOGLE_CLIENT_IDS: z.string().optional(),

  /** The https domain invite links live on, e.g. money.veyastudio.in. Needs the AASA file served there. */
  APP_LINK_DOMAIN: z.string().optional(),
  /** Where the invite page sends people who don't have the app yet. */
  APP_STORE_URL: z.string().url().optional(),
  /** The app's App Store id (the digits in its App Store link). Puts Safari's own banner on the invite page: "Get"
   * without the app, "Open" with it, which opens the invite in the app. */
  APP_STORE_ID: z.string().regex(/^\d+$/).optional(),

  /** Checks a UPI ID with a payment provider. "none" only checks the format. */
  UPI_PROVIDER: z.enum(['none']).default('none'),

  APNS_KEY_ID: z.string().optional(),
  APNS_TEAM_ID: z.string().optional(),
  /** Contents of the .p8 key (newlines as \n), or use APNS_KEY_PATH. */
  APNS_KEY: z.string().optional(),
  APNS_KEY_PATH: z.string().optional(),
  APNS_PRODUCTION: bool.default(false),

  S3_ENDPOINT: z.string().url().optional(),
  /** What the phone uses to reach storage (differs from S3_ENDPOINT inside Docker). */
  S3_PUBLIC_ENDPOINT: z.string().url().optional(),
  S3_REGION: z.string().default('ap-south-1'),
  S3_BUCKET: z.string().default('veyamoney-receipts'),
  S3_ACCESS_KEY: z.string().optional(),
  S3_SECRET_KEY: z.string().optional(),

  ANTHROPIC_API_KEY: z.string().optional(),
  AI_MODEL: z.string().default('claude-sonnet-5-5'),
  /** Wren tokens (in + out) one person can use per day, India time. */
  AI_DAILY_TOKENS: z.coerce.number().int().positive().default(200_000),

  /**
   * Changed after the database is restored from a backup (OP6; see ops/railway-backup/backup.sh): any value new to a
   * phone makes it drop what it pulled and fetch everything again. Unset: phones carry on as they are.
   */
  DATA_EPOCH: z.string().trim().min(1).max(40).optional(),

  /** The oldest app version allowed (e.g. 1.2). Older apps show "Update Veya Money" (see /v1/app/config). */
  MIN_APP_VERSION: z.string().regex(/^\d+(\.\d+){0,2}$/).optional(),
  /** Switches to turn a feature off without an App Store release. */
  FEATURE_WREN: bool.default(true),
  FEATURE_INVITES: bool.default(true),
  /**
   * Same-day fixes for the app's Shortcuts setup guides (Settings › Auto-logging) when an iOS update changes
   * Shortcuts. JSON keyed by guide (smsRs, smsINR, smsAccount, email, screenshot), each with any of: `link`, a
   * new iCloud shortcut link, or null to stop offering the ready-made shortcut (the app falls back to building
   * it by hand); `name`, the new shortcut's name if it changed; `maxIOS`, the newest iOS major to offer the
   * link on; `note`, a line shown on every step.
   * Unset: the app uses the links it ships with.
   */
  SHORTCUT_GUIDES: shortcutGuides.optional(),
  /**
   * Same-day fixes for how the app reads bank SMS, when a bank changes its wording. JSON:
   * `{"version": 2, "lists": {"debit": {"add": ["\\bdrawn\\b"]}, "offer": {"pattern": "…"}}, "maxBuiltIn": 1}`.
   * `add` puts patterns next to the app's own; `pattern` replaces them (only on apps whose own lists are
   * `maxBuiltIn` or older, when it's set). Raise `version` with every change: the app keeps the newest it has
   * seen, and reports which version failed to read an SMS. Unset: the app uses the lists it ships with.
   */
  PARSER_WORDS: parserWords.optional(),

  /** Bearer token Prometheus sends to scrape /metrics. Unset: open in development, off in production. */
  METRICS_TOKEN: z.string().min(16, 'METRICS_TOKEN must be at least 16 characters').optional(),
  /** Where the worker serves its own /metrics (it has no other HTTP server). */
  METRICS_PORT: z.coerce.number().int().default(9464),

  /** Bearer token for /admin (failed jobs, user lookup). Unset: /admin doesn't exist. */
  ADMIN_TOKEN: z.string().min(32, 'ADMIN_TOKEN must be at least 32 characters').optional(),

  /** Sentry error reports for the API and the worker. Unset: Sentry stays off. */
  SENTRY_DSN: z.string().url().optional(),
  /** Defaults to NODE_ENV. */
  SENTRY_ENVIRONMENT: z.string().optional(),
  /** Defaults to GIT_SHA, Railway's RAILWAY_GIT_COMMIT_SHA, or RELEASE, whichever is set. */
  SENTRY_RELEASE: z.string().optional(),
  /** Share of requests traced (0 to 1). 0: errors only, which keeps it cheap. */
  SENTRY_TRACES_SAMPLE_RATE: z.coerce.number().min(0).max(1).default(0),
}).transform((c) => ({ ...c, DEV_SIGN_IN: c.DEV_SIGN_IN ?? c.NODE_ENV !== 'production' }));

// Treat `FOO=` as unset, so an empty line in .env or compose doesn't fail validation.
const env = Object.fromEntries(Object.entries(process.env).filter(([, v]) => v !== ''));
const parsed = schema.safeParse(env);
if (!parsed.success) {
  console.error('Invalid environment:', parsed.error.flatten().fieldErrors);
  process.exit(1);
}

export const config = parsed.data;
export const isProd = config.NODE_ENV === 'production';
export const isTest = config.NODE_ENV === 'test';

/** Settings that are fine on a laptop but must never go live. */
export function productionProblems(c: typeof config): string[] {
  const problems: string[] = [];
  if (/dev-only|change-me|0123456789abcdef/i.test(c.JWT_SECRET)) problems.push('JWT_SECRET is the development example: make a new one (openssl rand -hex 32)');
  if (c.CORS_ORIGIN.split(',').some((o) => o.trim() === '*')) problems.push('CORS_ORIGIN is "*": list the origins, or leave it empty');
  if (c.DEV_SIGN_IN) problems.push('DEV_SIGN_IN is on: set it to false (it signs anyone in without a check)');
  if (c.S3_ACCESS_KEY === 'veyamoney' || c.S3_SECRET_KEY === 'veyamoney-secret') problems.push('S3 keys are the local storage ones');
  return problems;
}

if (isProd) {
  const problems = productionProblems(config);
  if (problems.length) {
    console.error('Not starting in production:\n- ' + problems.join('\n- '));
    process.exit(1);
  }
}
