import { readFileSync } from 'node:fs';
import apn from '@parse/node-apn';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { logger } from '../lib/logger.js';
import { pushesSent } from '../lib/metrics.js';
import { pushLog, type PushJob } from '../lib/queue.js';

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

export async function sendPush(job: PushJob): Promise<{ sent: number; failed: number }> {
  const { muted, hidden } = await settingsOf(job.userIds, job.topic, job.groupId);
  // Only someone still signed in somewhere: a phone whose session ended (signed out everywhere, expired) keeps
  // its token registered until the app next opens, and must not go on showing this account's money.
  const signedIn = new Set((await prisma.session.findMany({
    where: { userId: { in: job.userIds }, revokedAt: null, expiresAt: { gt: new Date() } }, select: { userId: true }, distinct: ['userId'],
  })).map((s) => s.userId));
  const devices = (await prisma.device.findMany({ where: { userId: { in: job.userIds.filter((u) => !muted.has(u) && signedIn.has(u)) } } }))
    .filter((d) => !remindsItself(d, job.topic, job.changedAt));
  if (devices.length === 0) return { sent: 0, failed: 0 };

  let sent = 0;
  let failed = 0;
  for (const [env, hide] of [['sandbox', false], ['sandbox', true], ['production', false], ['production', true]] as const) {
    const tokens = devices.filter((d) => d.environment === env && hidden.has(d.userId) === hide).map((d) => d.token);
    if (tokens.length === 0) continue;
    const p = provider(env);
    if (!p) {
      logger.info({ ...pushLog(job), devices: tokens.length }, 'push (APNs not set up, logged only)');
      continue;
    }
    const note = new apn.Notification();
    note.topic = config.APPLE_BUNDLE_ID;
    note.alert = hide ? { title: withoutAmounts(job.title), body: withoutAmounts(job.body) } : { title: job.title, body: job.body };
    note.sound = 'default';
    note.threadId = job.collapseId ?? 'veyamoney';
    if (job.collapseId) note.collapseId = job.collapseId;
    note.payload = { link: job.link ?? null };

    const result = await p.send(note, tokens);
    sent += result.sent.length;
    failed += result.failed.length;
    // Tokens Apple says are dead (app deleted, token rotated) are dropped so we stop trying.
    const dead = result.failed
      .filter((f) => f.status === 410 || ['BadDeviceToken', 'Unregistered', 'DeviceTokenNotForTopic'].includes(f.response?.reason ?? ''))
      .map((f) => f.device);
    if (dead.length) await prisma.device.deleteMany({ where: { token: { in: dead } } });
    for (const f of result.failed) logger.warn({ status: f.status, reason: f.response?.reason, error: f.error?.message }, 'push failed');
    logger.info({ ...pushLog(job), environment: env, sent: result.sent.length, failed: result.failed.length }, 'push sent');
    pushesSent.inc({ environment: env, result: 'sent' }, result.sent.length);
    pushesSent.inc({ environment: env, result: 'failed' }, result.failed.length);
  }
  return { sent, failed };
}

export function closePush() {
  for (const p of providers.values()) p.shutdown();
}
