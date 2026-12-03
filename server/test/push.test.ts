import { describe, expect, it } from 'vitest';
import { prisma } from '../src/lib/db.js';
import { remindsItself } from '../src/worker/push.js';
import { api, signIn } from './helpers.js';

describe('bill reminders: the phone or the server, never both', () => {
  it('a phone that reminds itself and opened lately gets no bill push; groups still go to it', () => {
    const now = Date.now();
    const recent = { localReminders: true, updatedAt: new Date(now - 2 * 24 * 3600_000) };
    expect(remindsItself(recent, 'Bills')).toBe(true);
    expect(remindsItself(recent, 'Groups')).toBe(false);
    // Hasn't opened for three weeks: its own reminders may have run out, so the server sends them again.
    expect(remindsItself({ localReminders: true, updatedAt: new Date(now - 22 * 24 * 3600_000) }, 'Bills')).toBe(false);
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
