import { Router, type NextFunction, type Request, type Response } from 'express';
import { config } from '../config.js';
import { logger } from '../lib/logger.js';
import { appOpens, iosVersion } from '../lib/metrics.js';
import { slowParserList } from '../lib/parserCheck.js';
import { tokenUser } from '../lib/tokens.js';
import { opensLimiter } from '../middleware/rateLimit.js';

export const appConfigRouter = Router();

/**
 * What the app checks at launch, before sign-in: the oldest version still allowed (older apps show
 * "Update Veya Money"), where to get the new one, which features are switched on, and any changes to the
 * Shortcuts setup guides. Changing these is an edit to the server's settings, not an App Store release.
 */
/** Whose app is asking, if it's signed in (one of our tokens, expired is fine: it's usually a while since the
 *  last open; no database lookup). */
async function opener(req: Request, res: Response, next: NextFunction) {
  const token = /^Bearer (.+)$/.exec(req.header('authorization') ?? '')?.[1];
  res.locals.opener = token ? await tokenUser(token) : null;
  next();
}

/** The word lists, if they pass the sample-SMS time check (checked once per value; start-up checks them too). */
let checked: { words: unknown; safe: boolean } | null = null;
function parserWordsToSend() {
  const words = config.PARSER_WORDS ?? null;
  if (!words) return null;
  if (checked?.words !== words) {
    const slow = slowParserList(words);
    if (slow) logger.error({ list: slow }, 'PARSER_WORDS too slow on the sample SMS: sending none');
    checked = { words, safe: !slow };
  }
  return checked.safe ? words : null;
}

appConfigRouter.get('/config', opener, opensLimiter, (req, res) => {
  // Asked at launch and on coming back to the app: the "opens" that captures are measured against. Only
  // signed-in apps count, a few an hour each at most, so nobody can fake opens for an iOS version and set off
  // "quiet on one iOS version". The answer itself is the same for everyone.
  if (res.locals.opener && !res.locals.overOpens) appOpens.inc({ ios: iosVersion(req) });
  res.set('cache-control', 'public, max-age=300').json({
    minimumVersion: config.MIN_APP_VERSION ?? null,
    appStoreUrl: config.APP_STORE_URL ?? null,
    features: { wren: config.FEATURE_WREN, invites: config.FEATURE_INVITES },
    guides: config.SHORTCUT_GUIDES ?? {},
    // Changes to how bank SMS are read (null: the app's own word lists).
    parserWords: parserWordsToSend(),
    // New after a database restore: phones drop what they pulled and fetch everything again (OP6).
    dataEpoch: config.DATA_EPOCH ?? null,
  });
});
