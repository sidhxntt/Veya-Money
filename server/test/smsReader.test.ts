import { afterEach, describe, expect, it } from 'vitest';
import { config, parserWords } from '../src/config.js';
import { prisma } from '../src/lib/db.js';
import { runCleanup } from '../src/worker/cleanup.js';
import { api, signIn } from './helpers.js';

const saved = { ...config };
afterEach(() => {
  Object.assign(config, saved);
});

describe('word lists for reading bank SMS (P9)', () => {
  it('are none until PARSER_WORDS is set, then go to every app with their version', async () => {
    expect((await api().get('/v1/app/config').expect(200)).body.parserWords).toBeNull();
    config.PARSER_WORDS = { version: 3, lists: { debit: { add: ['\\bdrawn\\s+from\\b'] }, offer: { pattern: '\\bvalid\\s+till\\b' } }, maxBuiltIn: 1 };
    const res = await api().get('/v1/app/config').expect(200);
    expect(res.body.parserWords).toEqual(config.PARSER_WORDS);
  });

  it('refuses PARSER_WORDS that aren\'t JSON, have no version, name an unknown list, or hold a broken pattern', () => {
    const check = (value: string) => parserWords.safeParse(value).success;
    expect(check('{"version":2,"lists":{"debit":{"add":["\\\\bdrawn\\\\b"]},"credit":{"pattern":"\\\\bcredited\\\\b|जमा"}}}')).toBe(true);
    expect(check('not json')).toBe(false);
    expect(check('{"lists":{"debit":{"add":["x"]}}}')).toBe(false);
    expect(check('{"version":2,"lists":{"payee":{"add":["x"]}}}')).toBe(false);
    expect(check('{"version":2,"lists":{"debit":{"add":["(unclosed"]}}}')).toBe(false);
    expect(check('{"version":2,"lists":{"debit":{"remove":["x"]}}}')).toBe(false);
  });
});

describe('bank SMS the app couldn\'t read (P10)', () => {
  it('are counted by bank, reason and word lists, and nothing else is taken', async () => {
    config.PARSER_WORDS = { version: 4, lists: {} };
    const s = await signIn();
    await api().post('/v1/captures/unread').set(s.auth)
      .send({ words: 4, items: [{ bank: 'hdfc', reason: 'no_amount', count: 3 }, { bank: 'unknown', reason: 'offer', count: 1 }] })
      .expect(204);
    await api().post('/v1/captures/unread').set(s.auth).send({ words: 0, items: [{ bank: 'sbi', reason: 'no_direction', count: 2 }] }).expect(204);
    await api().post('/v1/captures/unread').set(s.auth).send({ words: 2, items: [{ bank: 'axis', reason: 'notice', count: 1 }] }).expect(204);
    // A made-up bank or reason, a count of 0, nothing to count, or no sign-in: refused.
    await api().post('/v1/captures/unread').set(s.auth).send({ items: [{ bank: 'evilbank', reason: 'no_amount', count: 1 }] }).expect(400);
    await api().post('/v1/captures/unread').set(s.auth).send({ items: [{ bank: 'hdfc', reason: 'typo', count: 1 }] }).expect(400);
    await api().post('/v1/captures/unread').set(s.auth).send({ items: [{ bank: 'hdfc', reason: 'no_amount', count: 0 }] }).expect(400);
    await api().post('/v1/captures/unread').set(s.auth).send({ items: [] }).expect(400);
    await api().post('/v1/captures/unread').send({ items: [{ bank: 'hdfc', reason: 'no_amount', count: 1 }] }).expect(401);

    const metrics = (await api().get('/metrics').expect(200)).text;
    expect(metrics).toMatch(/veyamoney_sms_unread_total\{bank="hdfc",reason="no_amount",words="current"\} [3-9]/);
    expect(metrics).toMatch(/veyamoney_sms_unread_total\{bank="unknown",reason="offer",words="current"\} [1-9]/);
    expect(metrics).toMatch(/veyamoney_sms_unread_total\{bank="sbi",reason="no_direction",words="builtin"\} [2-9]/);
    expect(metrics).toMatch(/veyamoney_sms_unread_total\{bank="axis",reason="notice",words="older"\} [1-9]/);
    expect(metrics).not.toContain('evilbank');
  });
});

describe('sending an SMS that was read wrong (P11)', () => {
  it('keeps the masked text apart from the account, refuses any digit, and is cleared after 90 days', async () => {
    const s = await signIn();
    const text = 'Rs.X,XXX.XX debited from A/c XXXXXX on XX-XX-XX to VPA kabir.r@okicici. Ref XXXXXXXXXXXX';
    await api().post('/v1/captures/report').set(s.auth).set('X-App-Version', '1.0.2')
      .send({ text, bank: 'hdfc', problem: 'amount', words: 3 }).expect(204);

    // A digit the phone missed, in any script, is refused, not kept.
    await api().post('/v1/captures/report').set(s.auth).send({ text: 'Rs.450 debited', bank: 'hdfc', problem: 'amount' }).expect(400);
    await api().post('/v1/captures/report').set(s.auth).send({ text: 'रु ४५० डेबिट', bank: 'sbi', problem: 'missed' }).expect(400);
    await api().post('/v1/captures/report').set(s.auth).send({ text: 'Rs.XXX debited', bank: 'hdfc', problem: 'everything' }).expect(400);
    await api().post('/v1/captures/report').send({ text: 'Rs.XXX debited', problem: 'missed' }).expect(401);

    const kept = await prisma.smsReport.findMany({ where: { text } });
    expect(kept).toHaveLength(1);
    expect(kept[0]).toMatchObject({ bank: 'hdfc', problem: 'amount', words: 3, appVersion: '1.0.2' });
    // Nothing about who sent it.
    expect(Object.keys(kept[0]!).sort()).toEqual(['appVersion', 'bank', 'createdAt', 'id', 'problem', 'text', 'words']);
    expect(JSON.stringify(kept[0])).not.toContain(s.userId);
    expect((await api().get('/metrics').expect(200)).text).toMatch(/veyamoney_sms_reports_total\{bank="hdfc",problem="amount"\} [1-9]/);

    // Whoever runs Veya Money reads them in /admin.
    config.ADMIN_TOKEN = 'a'.repeat(40);
    const admin = { Authorization: `Bearer ${'a'.repeat(40)}` };
    const listed = await api().get('/admin/sms-reports?bank=hdfc').set(admin).expect(200);
    expect(listed.body.reports.map((r: { text: string }) => r.text)).toContain(text);
    await api().get('/admin/sms-reports').expect(401);

    const old = await prisma.smsReport.create({ data: { text: 'Rs.XXX old', bank: 'sbi', problem: 'missed', createdAt: new Date(Date.now() - 91 * 86_400_000) } });
    const removed = await runCleanup();
    expect(removed.smsReports).toBeGreaterThanOrEqual(1);
    expect(await prisma.smsReport.findUnique({ where: { id: old.id } })).toBeNull();
    expect(await prisma.smsReport.findUnique({ where: { id: kept[0]!.id } })).not.toBeNull();
  });
});
