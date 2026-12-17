import Anthropic from '@anthropic-ai/sdk';
import { z } from 'zod';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { logger } from '../lib/logger.js';
import { redis } from '../lib/queue.js';

/**
 * The weekly money magazine (Profile › Money Weekly in the app): one issue a week for everyone, written by the model
 * from what web search finds that week on trusted Indian sites, and only about India: how Indians are spending, and
 * how they save and invest. The sister of Veya Health's (its server/app/services/magazine.py).
 *
 * Nothing is made up: a story may only cite a page its own searches returned, and one whose source isn't among them is
 * dropped (`keep`). An issue with fewer than three sourced stories isn't kept, and last week's stays up. It never says
 * what to buy: no named fund, share, coin, card or lender as something to choose. No personal data goes in or comes
 * out. Written by the worker in the week's first hours (Monday, India time); opening the magazine never writes one.
 */

/** Writing an issue searches the web and costs a few minutes and tokens: a week gets at most this many attempts. */
const TRIES_PER_WEEK = 4;

/**
 * Only these sites are searched: India's money regulators and statistics, and Indian news sites. A site covers its
 * subdomains. One that blocks Anthropic's crawler fails the whole search, so `research` leaves out any the API names
 * and searches again; the news sites here are ones Veya Health's magazine already found open (7 Dec 2026).
 */
const DOMAINS = [
  // Regulators, statistics and investor education
  'rbi.org.in', 'sebi.gov.in', 'amfiindia.com', 'npci.org.in', 'mospi.gov.in', 'pib.gov.in', 'pfrda.org.in', 'epfindia.gov.in',
  'irdai.gov.in', 'incometax.gov.in', 'nism.ac.in', 'ncfe.org.in', 'cybercrime.gov.in',
  // Indian news sites
  'business-standard.com', 'theprint.in', 'scroll.in', 'thewire.in', 'thequint.com', 'theweek.in', 'outlookindia.com', 'outlookmoney.com',
  'frontline.thehindu.com', 'deccanherald.com', 'tribuneindia.com',
];

/** What a story is about, from this list only. The app matches them to the person's own numbers on the iPhone ("For
 *  you"), so the server never learns which stories matter to whom. Kept in step with `MoneyTopic` in the app. */
export const TOPICS = [
  'spending', 'groceries', 'eating-out', 'travel', 'shopping', 'subscriptions', 'bills', 'rent', 'festivals', 'kids', 'salary',
  'credit-cards', 'loans', 'saving', 'emergency-fund', 'mutual-funds', 'shares', 'gold', 'deposits', 'retirement', 'insurance',
  'tax', 'property', 'upi', 'scams',
] as const;

const SYSTEM = `You are the editor of the Veya Money app's weekly magazine, read by adults in India, most of them in their
twenties and thirties. It is only about India: every story is about Indians, Indian data or money in India.
Use web search to write this week's issue: 6 to 8 stories a reader would want to tell a friend about.
- 3 or 4 stories on how Indians are spending right now: household spending surveys, UPI and card numbers, food,
  rent, travel, festivals and prices, what is changing and for whom.
- 2 or 3 stories on how Indians save and invest, and the plans open to them: SIPs, index funds, PPF, EPF, NPS, deposits,
  gold, insurance, and changes to their rules or rates. Explain how the thing works, who it tends to suit, what it
  costs and how it can go wrong.
- 1 or 2 well-established money facts or scams most Indians get wrong, from an Indian authority's page.
Skip announcements and market moves that change nothing for a reader, and anything heard a hundred times.
Return only JSON, with no prose, in exactly this shape:
{"title": str, "stories": [{"kind": "spending"|"investing"|"fact", "kicker": str, "headline": str, "dek": str,
 "body": [str], "takeaway": str, "topics": [str], "source": {"name": str, "url": str, "published": "YYYY-MM-DD"|null}}]}
"topics" is 1 to 3 of exactly these words: ${TOPICS.join(', ')}.
"title" is the issue's cover line (at most 8 words). "kicker" is 1 to 3 words naming the topic. "headline" is at most 70
characters and says the finding, not the topic. "dek" is one sentence. "body" is 2 to 3 short paragraphs in plain
everyday words, amounts in Indian style (₹1,23,456, lakh, crore). "takeaway" is one practical line anyone can use.
"source" is the one page the story comes from: its site's name, its exact address as your search returned it, and its
date if it shows one. Prefer the regulator's or the survey's own page to a newspaper's report of it.
Rules: every fact, number and claim must come from the page you cite, and that page must be one your searches returned;
never invent a survey, a number or an address. Write it in your own words. Leave a story out rather than guess.
Never tell readers to buy, sell, choose or avoid a named fund, share, coin, card, app, insurer or lender, never promise or
predict a return, and never say what someone should put their money in: explain, and for a decision send them to a
SEBI-registered adviser. A takeaway is a habit, a check or a question to ask, never a product.
Each story is about a different topic; the first is the cover story and the most surprising one.`;

const storyShape = z.object({
  kind: z.enum(['spending', 'investing', 'fact']),
  kicker: z.string().trim().min(1).max(40),
  headline: z.string().trim().min(4).max(120),
  dek: z.string().trim().max(300),
  body: z.array(z.string()).min(1).max(5),
  takeaway: z.string().trim().min(1).max(300),
  topics: z.array(z.string()).max(12).default([]),
  source: z.object({ name: z.string().trim().min(1).max(80), url: z.string().url().max(600), published: z.string().nullish() }),
});
export type Story = Omit<z.infer<typeof storyShape>, 'source'> & { source: { name: string; url: string; published: string | null } };
export interface Issue { title: string; week: string; stories: Story[]; writtenAt: string }

/** The Monday of the week it is in India, YYYY-MM-DD. */
export function thisWeek(now = new Date()): string {
  const india = new Date(now.getTime() + 5.5 * 3600_000);
  india.setUTCDate(india.getUTCDate() - ((india.getUTCDay() + 6) % 7));
  return india.toISOString().slice(0, 10);
}

/** An address as compared: no fragment or trailing slash, the host in lower case without www, http and https the same. */
function plain(url: string): string {
  try {
    const u = new URL(url.trim());
    return `${u.hostname.toLowerCase().replace(/^www\./, '')}${u.pathname.replace(/\/+$/, '')}${u.search}`;
  } catch {
    return url;
  }
}

/** What makes a story about India: the country, its people, its money bodies and systems, its states and big cities. */
const INDIAN = /₹|\b(?:india|indians?|bharat|rbi|sebi|npci|upi|amfi|epfo?|ppf|nps|irdai|rupees?|lakh|crore|andhra|assam|bihar|goa|gujarat|haryana|himachal|jharkhand|karnataka|kerala|madhya pradesh|maharashtra|odisha|punjab|rajasthan|tamil nadu|telangana|uttar pradesh|uttarakhand|west bengal|kashmir|delhi|mumbai|kolkata|chennai|bengaluru|bangalore|hyderabad|pune|ahmedabad|jaipur|lucknow|surat|indore)\b/i;

/** A takeaway that tells people to put money somewhere, or promises what they'd get. */
const TELLS_TO_BUY = /^\W*(?:buy|sell|invest)\b|\binvest\s+in\b|\bput\s+(?:your\s+|some\s+)?(?:money|savings)\s+in(?:to)?\b|\bguaranteed\s+returns?\b|\bwill\s+(?:double|grow)\b/i;

/** The JSON in a reply, even with a fence or a line around it. */
function json(text: string): Record<string, unknown> {
  const from = text.indexOf('{'), to = text.lastIndexOf('}');
  if (from < 0 || to <= from) return {};
  try {
    return JSON.parse(text.slice(from, to + 1)) as Record<string, unknown>;
  } catch {
    return {};
  }
}

/** The stories that are well formed, about India, sell nothing and cite a page the searches returned. Null when fewer than three. */
export function keep(text: string, found: Set<string>, week: string, now = new Date()): Issue | null {
  const data = json(text);
  const seen = new Set([...found].map(plain));
  const stories: Story[] = [];
  for (const raw of Array.isArray(data.stories) ? data.stories : []) {
    const parsed = storyShape.safeParse(raw);
    if (!parsed.success) continue;
    const story = parsed.data;
    const body = story.body.map((p) => p.replace(/\s+/g, ' ').trim()).filter(Boolean);
    const dropped = !seen.has(plain(story.source.url)) ? 'its source was not in the search results'
      : !INDIAN.test([story.headline, story.dek, body[0] ?? ''].join(' ')) ? 'it is not about India'
        : TELLS_TO_BUY.test(story.takeaway) ? 'its takeaway tells people where to put money'
          : body.length === 0 ? 'it is empty' : null;
    if (dropped) {
      logger.info({ why: dropped }, 'magazine: dropped a story');
      continue;
    }
    const topics = [...new Set(story.topics.map((t) => t.trim().toLowerCase()))].filter((t) => (TOPICS as readonly string[]).includes(t)).slice(0, 3);
    const published = /^\d{4}-\d{2}-\d{2}$/.test(story.source.published ?? '') ? story.source.published! : null;
    if (stories.length < 10) stories.push({ ...story, body, topics, source: { ...story.source, published } });
  }
  if (stories.length < 3) return null;
  return { title: String(data.title ?? '').trim().slice(0, 120) || 'This week in money', week, stories, writtenAt: now.toISOString() };
}

/** The newest issue there is: this week's, or last week's until this week's is written. */
export async function latestIssue(): Promise<Issue | null> {
  const rows = await prisma.$queryRaw<{ content: Issue }[]>`SELECT content FROM magazine_issues ORDER BY week DESC LIMIT 1`;
  return rows[0]?.content ?? null;
}

async function written(week: string): Promise<boolean> {
  const rows = await prisma.$queryRaw<unknown[]>`SELECT 1 FROM magazine_issues WHERE week = ${week}::date`;
  return rows.length > 0;
}

/** A story as Wren reads it when someone asks about it: the server's own copy, named "<week>:<position in the issue>". */
export async function storyText(id: string): Promise<string | null> {
  const [, week, index] = /^(\d{4}-\d{2}-\d{2}):(\d{1,2})$/.exec(id) ?? [];
  if (!week) return null;
  const rows = await prisma.$queryRaw<{ content: Issue }[]>`SELECT content FROM magazine_issues WHERE week = ${week}::date`;
  const story = rows[0]?.content.stories[Number(index)];
  if (!story) return null;
  return [story.headline, story.dek, ...story.body, `Takeaway: ${story.takeaway}`, `Source: ${story.source.name}, ${story.source.url}`].join('\n\n');
}

/**
 * The model's answer and every address its searches returned. A long search that pauses is carried on, up to three
 * times. Sites the API says it can't reach are left out and it starts again.
 */
async function research(week: string, now: Date): Promise<{ text: string; found: Set<string> }> {
  const client = new Anthropic({ apiKey: config.ANTHROPIC_API_KEY, maxRetries: 2, timeout: 600_000, fetch: (url, init) => globalThis.fetch(url, init) });
  const today = new Date(now.getTime() + 5.5 * 3600_000).toISOString().slice(0, 10);
  let domains = DOMAINS;
  for (let attempt = 0; ; attempt++) {
    const messages: Anthropic.Messages.MessageParam[] = [
      { role: 'user', content: `Today is ${today}. Write the issue for the week of ${week}.` },
    ];
    const found = new Set<string>();
    let text = '';
    try {
      for (let turn = 0; turn < 4; turn++) {
        const message = await client.messages.create({
          model: config.AI_MODEL,
          max_tokens: 12_000,
          system: SYSTEM,
          messages,
          tools: [{ type: 'web_search_20250305', name: 'web_search', max_uses: 12, allowed_domains: domains }],
        });
        for (const block of message.content) {
          if (block.type === 'web_search_tool_result' && Array.isArray(block.content)) for (const result of block.content) found.add(result.url);
        }
        text = message.content.flatMap((c) => (c.type === 'text' ? [c.text] : [])).join('');
        logger.info({ input: message.usage?.input_tokens, output: message.usage?.output_tokens, stop: message.stop_reason }, 'magazine usage');
        if (message.stop_reason !== 'pause_turn') break;
        messages.push({ role: 'assistant', content: message.content as Anthropic.Messages.ContentBlockParam[] });
      }
      return { text, found };
    } catch (err) {
      const blocked = err instanceof Anthropic.APIError && err.status === 400 ? domains.filter((d) => err.message.includes(d)) : [];
      if (!blocked.length || blocked.length === domains.length || attempt >= 2) throw err;
      logger.warn({ blocked }, 'magazine: searching without sites that block the crawler');
      domains = domains.filter((d) => !blocked.includes(d));
    }
  }
}

/** Counts this week's attempts, so a week whose writes keep failing can't keep paying for searches. */
async function mayTry(week: string): Promise<boolean> {
  if (!redis) return true;
  const key = `magazine-write:${week}`;
  const tries = await redis.incr(key);
  if (tries === 1) await redis.expire(key, 8 * 86_400);
  return tries <= TRIES_PER_WEEK;
}

/** Writes this week's issue if it isn't there yet. Returns what happened, for the job's result. */
export async function writeIssue(now = new Date()): Promise<string> {
  const week = thisWeek(now);
  if (!config.FEATURE_MAGAZINE) return 'off';
  if (!config.ANTHROPIC_API_KEY) return 'no model';
  if (await written(week)) return 'already written';
  if (!(await mayTry(week))) return 'tried enough this week';
  let issue: Issue | null;
  try {
    const { text, found } = await research(week, now);
    issue = keep(text, found, week, now);
  } catch (err) {
    logger.warn({ err: err instanceof Anthropic.APIError ? { status: err.status, message: err.message } : err }, "magazine: couldn't write this week's issue");
    return 'failed';
  }
  if (!issue) return 'too few sourced stories';
  await prisma.$executeRaw`
    INSERT INTO magazine_issues (week, content) VALUES (${week}::date, ${JSON.stringify(issue)}::jsonb) ON CONFLICT (week) DO NOTHING`;
  return `written: ${issue.stories.length} stories`;
}
