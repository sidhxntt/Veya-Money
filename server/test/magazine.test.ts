import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { config } from '../src/config.js';
import { prisma } from '../src/lib/db.js';
import { keep, thisWeek, writeIssue } from '../src/services/magazine.js';
import { api, signIn } from './helpers.js';

const saved = { ...config };
beforeEach(async () => { await prisma.$executeRaw`DELETE FROM magazine_issues`; });
afterEach(() => {
  Object.assign(config, saved);
  vi.unstubAllGlobals();
});

const story = (n: number, changes: object = {}) => ({
  kind: 'spending', kicker: 'UPI', headline: `Indians made record UPI payments, part ${n}`, dek: 'Small payments led the rise.',
  body: ['India paid for more tea and autos by phone.  ', ' '], takeaway: 'Check your small payments once a week.',
  topics: ['upi', 'spending', 'astrology'], source: { name: 'NPCI', url: `https://www.npci.org.in/story-${n}/`, published: '2026-12-10' }, ...changes,
});
const urls = [1, 2, 3, 4].map((n) => `https://npci.org.in/story-${n}`);
const text = (stories: object[]) => 'Here you go:\n```json\n' + JSON.stringify({ title: 'Small payments, big year', stories }) + '\n```';

describe('magazine', () => {
  it('weeks start on Monday in India', () => {
    // 19:00 UTC on Sunday is already Monday in India.
    expect(thisWeek(new Date('2026-12-13T19:00:00Z'))).toBe('2026-12-14');
    expect(thisWeek(new Date('2026-12-13T18:00:00Z'))).toBe('2026-12-07');
    expect(thisWeek(new Date('2026-12-20T10:00:00Z'))).toBe('2026-12-14');
  });

  it('keeps only sourced stories about India that sell nothing', () => {
    const issue = keep(text([
      story(1), story(2), story(3),
      story(9), // not a page the searches returned
      story(4, { headline: 'Americans are saving less', dek: 'A survey says so.', body: ['Savings fell.'] }),
      story(4, { takeaway: 'Invest in an index fund today.' }),
      { kind: 'spending' },
    ]), new Set(urls), '2026-12-14');
    expect(issue?.title).toBe('Small payments, big year');
    expect(issue?.stories.map((s) => s.source.url)).toEqual([1, 2, 3].map((n) => `https://www.npci.org.in/story-${n}/`));
    expect(issue?.stories[0]).toMatchObject({ topics: ['upi', 'spending'], body: ['India paid for more tea and autos by phone.'] });
    // Fewer than three isn't an issue.
    expect(keep(text([story(1), story(2)]), new Set(urls), '2026-12-14')).toBeNull();
    expect(keep('Sorry, I could not.', new Set(urls), '2026-12-14')).toBeNull();
  });

  it('is written once a week, without sites that block the crawler, and read by everyone', async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    const s = await signIn();
    expect((await api().get('/v1/magazine').set(s.auth).expect(200)).body).toEqual({ status: 'none', issue: null });

    const asked: string[][] = [];
    const fetch = vi.fn(async (_url: string, init: RequestInit) => {
      const sent = JSON.parse(String(init.body)) as { tools: { allowed_domains: string[] }[] };
      asked.push(sent.tools[0]!.allowed_domains);
      const headers = { 'content-type': 'application/json' };
      if (asked.length === 1) {
        return new Response(JSON.stringify({ type: 'error', error: { type: 'invalid_request_error', message: "The following domains are not accessible to our user agent: ['scroll.in']" } }), { status: 400, headers });
      }
      return new Response(JSON.stringify({
        stop_reason: 'end_turn', usage: { input_tokens: 1, output_tokens: 1 },
        content: [
          { type: 'web_search_tool_result', tool_use_id: 't', content: urls.map((url) => ({ type: 'web_search_result', url, title: 'x', encrypted_content: '' })) },
          { type: 'text', text: text([story(1), story(2), story(3)]) },
        ],
      }), { status: 200, headers });
    });
    vi.stubGlobal('fetch', fetch);
    const now = new Date('2026-12-15T06:00:00Z');
    expect(await writeIssue(now)).toBe('written: 3 stories');
    expect(asked[0]).toContain('scroll.in');
    expect(asked[1]).not.toContain('scroll.in');
    expect(await writeIssue(now)).toBe('already written');
    expect(fetch).toHaveBeenCalledTimes(2);

    const { body } = await api().get('/v1/magazine').set(s.auth).expect(200);
    expect(body).toMatchObject({ status: 'ready', issue: { week: '2026-12-14', title: 'Small payments, big year' } });
    expect(body.issue.stories).toHaveLength(3);
    config.FEATURE_MAGAZINE = false;
    expect((await api().get('/v1/magazine').set(s.auth).expect(200)).body).toEqual({ status: 'off', issue: null });
  });

  it('Wren reads the story and the card it is asked about', async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    const issue = keep(text([story(1), story(2), story(3)]), new Set(urls), '2026-12-14');
    await prisma.$executeRaw`INSERT INTO magazine_issues (week, content) VALUES ('2026-12-14'::date, ${JSON.stringify(issue)}::jsonb)`;
    let system = '';
    vi.stubGlobal('fetch', vi.fn(async (_url: string, init: RequestInit) => {
      system = String((JSON.parse(String(init.body)) as { system: string }).system);
      return new Response(JSON.stringify({ content: [{ type: 'text', text: 'Sure.' }] }), { status: 200, headers: { 'content-type': 'application/json' } });
    }));
    const s = await signIn();
    const messages = [{ role: 'user', content: 'What does this mean for me?' }];
    await api().post('/v1/ai/chat').set(s.auth).send({ messages, story: '2026-12-14:1' }).expect(200);
    expect(system).toContain('part 2');
    await api().post('/v1/ai/chat').set(s.auth).send({ messages, about: { title: 'Pace in December', facts: 'Spent ₹20,000 by day 15.' } }).expect(200);
    expect(system).toContain('Pace in December:\nSpent ₹20,000 by day 15.');
    expect(system).not.toContain('weekly magazine');
  });
});
