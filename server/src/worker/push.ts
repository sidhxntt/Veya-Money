import { readFileSync } from 'node:fs';
import apn from '@parse/node-apn';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { logger } from '../lib/logger.js';
import { pushesSent } from '../lib/metrics.js';
import type { PushJob } from '../lib/queue.js';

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

/** People who switched this kind of notification, or this group, off in the app's settings. */
async function mutedUsers(userIds: string[], topic: PushJob['topic'], groupId?: string): Promise<Set<string>> {
  if (!topic && !groupId) return new Set();
  const rows = await prisma.record.findMany({
    where: { userId: { in: userIds }, entity: 'settings', id: 'me', deleted: false },
    select: { userId: true, data: true },
  });
  return new Set(rows.filter((r) => mutes(r.data as Record<string, unknown>, topic, groupId)).map((r) => r.userId));
}

/**
 * A phone whose app schedules its own bill and EMI reminders (40 days ahead) and has opened in the last three
 * weeks gets them from itself, not from here: otherwise every reminder would come twice. One that hasn't
 * opened for longer may have run out of them, so the push goes to it again.
 */
const REMINDS_ITSELF_FOR = 21 * 24 * 3600_000;
export function remindsItself(device: { localReminders: boolean; updatedAt: Date }, topic: PushJob['topic']): boolean {
  return topic === 'Bills' && device.localReminders && Date.now() - device.updatedAt.getTime() < REMINDS_ITSELF_FOR;
}

export async function sendPush(job: PushJob): Promise<{ sent: number; failed: number }> {
  const muted = await mutedUsers(job.userIds, job.topic, job.groupId);
  const devices = (await prisma.device.findMany({ where: { userId: { in: job.userIds.filter((u) => !muted.has(u)) } } }))
    .filter((d) => !remindsItself(d, job.topic));
  if (devices.length === 0) return { sent: 0, failed: 0 };

  let sent = 0;
  let failed = 0;
  for (const env of ['sandbox', 'production'] as const) {
    const tokens = devices.filter((d) => d.environment === env).map((d) => d.token);
    if (tokens.length === 0) continue;
    const p = provider(env);
    if (!p) {
      logger.info({ title: job.title, body: job.body, devices: tokens.length }, 'push (APNs not set up, logged only)');
      continue;
    }
    const note = new apn.Notification();
    note.topic = config.APPLE_BUNDLE_ID;
    note.alert = { title: job.title, body: job.body };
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
    logger.info({ title: job.title, environment: env, sent: result.sent.length, failed: result.failed.length }, 'push sent');
    pushesSent.inc({ environment: env, result: 'sent' }, result.sent.length);
    pushesSent.inc({ environment: env, result: 'failed' }, result.failed.length);
  }
  return { sent, failed };
}

export function closePush() {
  for (const p of providers.values()) p.shutdown();
}
