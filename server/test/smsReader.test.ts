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

describe('sending an SMS in (P11, removed)', () => {
  it('is gone: nothing sent is read or kept', async () => {
    const s = await signIn();
    const res = await api().post('/v1/captures/report').set(s.auth)
      .send({ text: 'Rs.XXX debited', bank: 'hdfc', problem: 'amount' }).expect(410);
    expect(res.body.error.code).toBe('gone');
  });
});
