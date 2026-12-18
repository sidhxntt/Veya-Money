import { readFileSync } from 'node:fs';
import apn from '@parse/node-apn';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { logger } from '../lib/logger.js';
import { pushesSent } from '../lib/metrics.js';
import { enqueuePushLater, pushLog, type PushJob } from '../lib/queue.js';

type Env = 'sandbox' | 'production';
const providers = new Map<Env, apn.Provider>();

function apnsKey(): string | null {
  if (config.APNS_KEY) return config.APNS_KEY.replace(/\\n/g, '\n');
  if (config.APNS_KEY_PATH) return readFileSync(config.APNS_KEY_PATH, 'utf8');
  return null;
}

/** One APNs connection per environment (simulator/dev builds use sandbox, TestFlight/App Store use production). */
function provider(env: Env): apn.Provider | null {
  const key = apnsKey();
  if (!key || !config.APNS_KEY_ID || !config.APNS_TEAM_ID) return null;
  let p = providers.get(env);
  if (!p) {
    p = new apn.Provider({ token: { key, keyId: config.APNS_KEY_ID, teamId: config.APNS_TEAM_ID }, production: env === 'production' });
    providers.set(env, p);
  }
  return p;
}

/**
 * Whether someone's settings turn this push off: the switch for its kind (notifyGroups, notifyBills), or, for a
 * group's push, that one group muted (`mutedGroups`, a list of group ids; older apps don't send it).
 */
export function mutes(settings: Record<string, unknown>, topic: PushJob['topic'], groupId?: string): boolean {
  if (topic && settings[`notify${topic}`] === false) return true;
  const muted = settings.mutedGroups;
  return !!groupId && Array.isArray(muted) && muted.includes(groupId);
}

/**
 * People who switched this kind of notification, or this group, off in the app's settings (`muted`), and people
 * who hide amounts in the app (`hidden`): their pushes say what happened without the figure, since a
 * notification shows on a locked phone.
 */
async function settingsOf(userIds: string[], topic: PushJob['topic'], groupId?: string): Promise<{ muted: Set<string>; hidden: Set<string> }> {
  const rows = await prisma.record.findMany({
    where: { userId: { in: userIds }, entity: 'settings', id: 'me', deleted: false },
    select: { userId: true, data: true },
  });
  const data = (r: (typeof rows)[number]) => (r.data ?? {}) as Record<string, unknown>;
  return {
    muted: new Set(rows.filter((r) => mutes(data(r), topic, groupId)).map((r) => r.userId)),
    hidden: new Set(rows.filter((r) => data(r).hideAmounts === true).map((r) => r.userId)),
  };
}

/** The same text with every rupee amount covered ("Asha paid ₹1,200" → "Asha paid ₹•••"). */
export const withoutAmounts = (text: string) => text.replace(/₹\s?[\d,]+(\.\d+)?/g, '₹•••');

/**
 * A phone whose app schedules its own bill and EMI reminders (40 days ahead) and has opened in the last 40
 * days gets them from itself, not from here: otherwise every reminder would come twice. One that hasn't
 * opened for longer has run out of them, so the push goes to it again.
 */
const REMINDS_ITSELF_FOR = 40 * 24 * 3600_000;
export function remindsItself(device: { localReminders: boolean; updatedAt: Date }, topic: PushJob['topic'], changedAt?: number): boolean {
  // The bill changed (on another phone, say) after this one last opened: what it scheduled is for the old bill.
  if (changedAt && device.updatedAt.getTime() < changedAt) return false;
  return topic === 'Bills' && device.localReminders && Date.now() - device.updatedAt.getTime() < REMINDS_ITSELF_FOR;
}

/**
 * Apple's answers that mean "not now" rather than "never": too many to this device (429), APNs busy or down
 * (500, 503), or no answer at all (the connection dropped). Those tokens are tried once more, a little later (RP9).
 */
export function tryLater(failure: { status?: number | string; error?: unknown }): boolean {
  const status = Number(failure.status);
  if (!failure.status && failure.error) return true;
  return status === 429 || status === 500 || status === 503;
}

/** How long before the one retry: a minute, so a busy APNs has time to recover. */
export const RETRY_AFTER = 60_000;

/** What sends to APNs; tests pass their own. */
type Sender = (env: Env) => Pick<apn.Provider, 'send'> | null;

/** The note for a job: a silent push carries no alert and only wakes the app (`content-available`). */
export function noteFor(job: PushJob, hide: boolean): apn.Notification {
  const note = new apn.Notification();
  note.topic = config.APPLE_BUNDLE_ID;
  if (job.silent) {
    note.contentAvailable = true;
    note.pushType = 'background';
    // Apple asks for low priority on background pushes, or it may throttle them.
    note.priority = 5;
    note.payload = { kind: job.collapseId ?? 'refresh' };
    return note;
  }
  note.alert = hide ? { title: withoutAmounts(job.title), body: withoutAmounts(job.body) } : { title: job.title, body: job.body };
  note.sound = 'default';
  note.threadId = job.collapseId ?? 'veyamoney';
  if (job.collapseId) note.collapseId = job.collapseId;
  note.payload = { link: job.link ?? null };
  return note;
}

export async function sendPush(job: PushJob, apns: Sender = provider): Promise<{ sent: number; failed: number; retrying: number }> {
  const { muted: mutedBy, hidden } = await settingsOf(job.userIds, job.topic, job.groupId);
  // A silent push shows nothing, so no switch turns it off; it only goes to phones that would act on it.
  const muted = job.silent ? new Set<string>() : mutedBy;
  // Only someone still signed in somewhere: a phone whose session ended (signed out everywhere, expired) keeps
  // its token registered until the app next opens, and must not go on showing this account's money.
  const signedIn = new Set((await prisma.session.findMany({
    where: { userId: { in: job.userIds }, revokedAt: null, expiresAt: { gt: new Date() } }, select: { userId: true }, distinct: ['userId'],
  })).map((s) => s.userId));
  const devices = (await prisma.device.findMany({ where: { userId: { in: job.userIds.filter((u) => !muted.has(u) && signedIn.has(u)) } } }))
    .filter((d) => job.silent || !remindsItself(d, job.topic, job.changedAt))
    .filter((d) => !job.tokens || job.tokens.includes(d.token));
  if (devices.length === 0) return { sent: 0, failed: 0, retrying: 0 };

  let sent = 0;
  let failed = 0;
  const again: string[] = [];
  for (const [env, hide] of [['sandbox', false], ['sandbox', true], ['production', false], ['production', true]] as const) {
    const tokens = devices.filter((d) => d.environment === env && hidden.has(d.userId) === hide).map((d) => d.token);
    if (tokens.length === 0) continue;
    const p = apns(env);
    if (!p) {
      logger.info({ ...pushLog(job), devices: tokens.length }, 'push (APNs not set up, logged only)');
      continue;
    }
    const result = await p.send(noteFor(job, hide), tokens);
    sent += result.sent.length;
    failed += result.failed.length;
    // Tokens Apple says are dead (app deleted, token rotated) are dropped so we stop trying.
    const dead = result.failed
      .filter((f) => f.status === 410 || ['BadDeviceToken', 'Unregistered', 'DeviceTokenNotForTopic'].includes(f.response?.reason ?? ''))
      .map((f) => f.device);
    if (dead.length) await prisma.device.deleteMany({ where: { token: { in: dead } } });
    for (const f of result.failed) logger.warn({ status: f.status, reason: f.response?.reason, error: f.error?.message }, 'push failed');
    again.push(...result.failed.filter((f) => tryLater(f) && !dead.includes(f.device)).map((f) => f.device));
    logger.info({ ...pushLog(job), environment: env, sent: result.sent.length, failed: result.failed.length }, 'push sent');
    pushesSent.inc({ environment: env, result: 'sent' }, result.sent.length);
    pushesSent.inc({ environment: env, result: 'failed' }, result.failed.length);
  }
  // "Try later": once more, after a minute, to those tokens only. A retry that fails the same way is left there.
  if (again.length && !job.retry) {
    await enqueuePushLater({ ...job, tokens: again, retry: 1 }, RETRY_AFTER)
      .catch((err) => logger.warn({ err }, 'push retry not queued'));
    logger.info({ ...pushLog(job), retrying: again.length }, 'push: some devices to try again later');
  }
  return { sent, failed, retrying: job.retry ? 0 : again.length };
}

export function closePush() {
  for (const p of providers.values()) p.shutdown();
}
