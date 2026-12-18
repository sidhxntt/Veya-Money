import { describe, expect, it, vi } from 'vitest';
import { prisma } from '../src/lib/db.js';
import { logger } from '../src/lib/logger.js';
import { enqueuePush } from '../src/lib/queue.js';
import { mutes, remindsItself, sendPush } from '../src/worker/push.js';
import { api, signIn } from './helpers.js';

describe('bill reminders: the phone or the server, never both', () => {
  it('a phone that reminds itself and opened lately gets no bill push; groups still go to it', () => {
    const now = Date.now();
    const recent = { localReminders: true, updatedAt: new Date(now - 2 * 24 * 3600_000) };
    expect(remindsItself(recent, 'Bills')).toBe(true);
    expect(remindsItself(recent, 'Groups')).toBe(false);
    // Three weeks without opening: its own reminders run for 40 days, so the server still leaves it alone (RP4).
    expect(remindsItself({ localReminders: true, updatedAt: new Date(now - 22 * 24 * 3600_000) }, 'Bills')).toBe(true);
    // Past the 40 days: its own reminders have run out, so the server sends them again.
    expect(remindsItself({ localReminders: true, updatedAt: new Date(now - 41 * 24 * 3600_000) }, 'Bills')).toBe(false);
    // An older app that doesn't schedule its own.
    expect(remindsItself({ localReminders: false, updatedAt: new Date(now) }, 'Bills')).toBe(false);
  });

  it('the app says so when it registers, and an older app (without the field) keeps getting pushes', async () => {
    const s = await signIn();
    const token = 'ab'.repeat(32);
    await api().post('/v1/devices').set(s.auth).send({ token, environment: 'production', localReminders: true }).expect(201);
    expect((await prisma.device.findUnique({ where: { token } }))?.localReminders).toBe(true);
    await api().post('/v1/devices').set(s.auth).send({ token, environment: 'production' }).expect(201);
    expect((await prisma.device.findUnique({ where: { token } }))?.localReminders).toBe(false);
  });
});

describe('muting one group (edge case R20)', () => {
  it("a muted group's pushes stop; other groups, bills and older apps are untouched", () => {
    expect(mutes({ mutedGroups: ['g1'] }, 'Groups', 'g1')).toBe(true);
    expect(mutes({ mutedGroups: ['g1'] }, 'Groups', 'g2')).toBe(false);
    expect(mutes({ mutedGroups: ['g1'] }, 'Bills')).toBe(false);
    // The switch for every group still wins.
    expect(mutes({ notifyGroups: false }, 'Groups', 'g2')).toBe(true);
    // An app from before per-group muting sends no list.
    expect(mutes({ notifyGroups: true }, 'Groups', 'g1')).toBe(false);
    expect(mutes({ mutedGroups: 'g1' }, 'Groups', 'g1')).toBe(false);
  });
});

describe('push logs (edge case Q6)', () => {
  it('log ids only, never the title or body', async () => {
    const s = await signIn();
    const token = 'cd'.repeat(32);
    await api().post('/v1/devices').set(s.auth).send({ token, environment: 'production' }).expect(201);
    const me = (await prisma.device.findUniqueOrThrow({ where: { token } })).userId;
    const info = vi.spyOn(logger, 'info');
    const debug = vi.spyOn(logger, 'debug');
    try {
      const job = { userIds: [me], title: 'Kabir added Dinner', body: 'You owe Rs 1,200 in Goa', collapseId: 'group-1', topic: 'Groups' as const };
      await sendPush(job);
      await enqueuePush(job);
      const logged = JSON.stringify([...info.mock.calls, ...debug.mock.calls]);
      expect(logged).not.toContain('Kabir added Dinner');
      expect(logged).not.toContain('Rs 1,200');
      expect(logged).toContain('group-1');
    } finally {
      info.mockRestore();
      debug.mockRestore();
    }
  });
});
