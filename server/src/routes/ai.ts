import Anthropic from '@anthropic-ai/sdk';
import { Router } from 'express';
import { z } from 'zod';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { badRequest, tooMany, unavailable } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { body } from '../lib/validate.js';
import { me } from '../middleware/auth.js';
import { aiLimiter } from '../middleware/rateLimit.js';
import { wrenRequests, wrenTokens } from '../lib/metrics.js';
import { storyText } from '../services/magazine.js';

export const aiRouter = Router();

/**
 * Screens Wren can offer a button for. The names match the app's `AIAction` cases;
 * the app ignores any it doesn't know yet.
 */
export const AI_ACTIONS = [
  'openGroups', 'openBudgets', 'openBills', 'openGoals', 'openPlan', 'openInvest', 'addGoal', 'openRecurring', 'openInsights',
  'openPicture',
] as const;
export type AIActionName = (typeof AI_ACTIONS)[number];

const SYSTEM = `You are Wren, the assistant inside Veya Money, an Indian personal-finance app.
Amounts are in Indian rupees; write them like ₹1,23,456 (Indian grouping).
Be brief and warm: two or three short sentences, or a short list when comparing.
Only use the numbers in the context you are given. If something isn't there, say you can't see it.
You may explain general ideas (what an emergency fund is, why money needed soon is kept safer than long-term money)
and point to the app's Grow screen (open_screen name: openInvest). Never recommend specific funds, stocks or products,
never say how to split money between kinds of investment by percentage or amount, never predict returns, and never
give tax or legal advice; suggest a SEBI-registered adviser for those.
The context's "picture" is the user's financial picture: net worth, cash, what they keep each month, card dues
(carried or not), loans with what's left and their rates, and holdings by type. Use it for questions about where
they stand, and offer openPicture for it.
Always answer in text. When a screen in the app would help, also call open_screen once with it.`;

const TOOLS: Anthropic.Beta.Messages.BetaTool[] = [{
  name: 'open_screen',
  description: 'Offer the user a button under your reply that opens a screen in the app.',
  input_schema: {
    type: 'object',
    properties: {
      screen: { type: 'string', enum: AI_ACTIONS, description: 'Which screen to open.' },
    },
    required: ['screen'],
  },
}];

const chatInput = z.object({
  messages: z.array(z.object({ role: z.enum(['user', 'assistant']), content: z.string().min(1).max(4000) })).min(1).max(30),
  /**
   * A compact summary of the user's numbers, built on the phone (it decides what to share): this
   * month's spend by category, plan, goals, bills due. Never raw SMS or statements.
   */
  context: z.record(z.string(), z.unknown()).optional(),
  /** The card in the app the question is about ("Pace in December") and the figures on it. */
  about: z.object({ title: z.string().min(1).max(200), facts: z.string().max(4000) }).optional(),
  /** A magazine story it is about, "<week>:<position>": read from the server's own copy. */
  story: z.string().max(20).optional(),
});

/** Today's date in India, YYYY-MM-DD: the day Wren's cap counts against. */
const istDay = () => new Date(Date.now() + 5.5 * 3600_000).toISOString().slice(0, 10);

/** Tokens (in + out) this person has used with Wren today. */
async function tokensToday(userId: string): Promise<number> {
  const row = await prisma.aiUsage.findUnique({ where: { userId_day: { userId, day: new Date(istDay()) } } });
  return row ? row.inputTokens + row.outputTokens : 0;
}

/** Logs one answer's tokens and adds them to today's count. Never fails the answer. */
async function addUsage(userId: string, used: { input: number; output: number }, stream: boolean) {
  const input = Math.max(0, Math.round(used.input) || 0);
  const output = Math.max(0, Math.round(used.output) || 0);
  logger.info({ userId, inputTokens: input, outputTokens: output, stream }, 'wren usage');
  wrenTokens.inc({ direction: 'input' }, input);
  wrenTokens.inc({ direction: 'output' }, output);
  if (!input && !output) return;
  try {
    await prisma.$executeRaw`
      INSERT INTO ai_usage (user_id, day, input_tokens, output_tokens) VALUES (${userId}::uuid, ${istDay()}::date, ${input}, ${output})
      ON CONFLICT (user_id, day) DO UPDATE SET
        input_tokens = ai_usage.input_tokens + EXCLUDED.input_tokens,
        output_tokens = ai_usage.output_tokens + EXCLUDED.output_tokens,
        updated_at = now()`;
  } catch (err) {
    logger.warn({ err, userId }, 'could not save wren usage');
  }
}

/** Models that take Anthropic's server-side fallback (`fallbacks: "default"`) on the Claude API. */
const FALLBACK_MODELS = new Set(['claude-opus-5-5', 'claude-opus-5', 'claude-sonnet-5-5', 'claude-fable-5-1']);

/**
 * Checks the request can go (key set, last turn is the user's, today's cap not reached) and builds it.
 * Wren's answers are short chat replies: low effort keeps them quick and cheap, `max_tokens` leaves room
 * for the reply after any thinking, and if the model declines, Anthropic's recommended fallback answers.
 */
async function prepare(userId: string, input: z.infer<typeof chatInput>) {
  if (!config.ANTHROPIC_API_KEY) throw unavailable('Wren is not set up on this server');
  if (!config.FEATURE_WREN) throw unavailable('Wren is taking a short break');
  if (input.messages.at(-1)!.role !== 'user') throw badRequest('The last message must be from the user');
  if ((await tokensToday(userId)) >= config.AI_DAILY_TOKENS) throw tooMany('Wren has answered a lot today. Try again tomorrow.');
  const article = input.story ? await storyText(input.story) : null;
  const system = [
    SYSTEM,
    input.context && `The user's numbers (JSON):\n${JSON.stringify(input.context).slice(0, 12_000)}`,
    input.about && `They are asking from this card in the app, so answer about it first. ${input.about.title}:\n${input.about.facts}`,
    article && `They are asking about this story from the app's weekly magazine. Answer from it, and say so when something isn't in it:\n${article}`,
  ].filter(Boolean).join('\n\n');
  const fallback = FALLBACK_MODELS.has(config.AI_MODEL);
  return {
    model: config.AI_MODEL,
    max_tokens: 2_000,
    output_config: { effort: 'low' as const },
    system,
    messages: input.messages,
    tools: TOOLS,
    ...(fallback ? { betas: ['server-side-fallback-2026-07-01'], fallbacks: 'default' as const } : {}),
  };
}

/** Retries overloads and rate limits itself (twice). Made per request so tests can swap `fetch`. */
const anthropic = () => new Anthropic({
  apiKey: config.ANTHROPIC_API_KEY, maxRetries: 2, timeout: 45_000, fetch: (url, init) => globalThis.fetch(url, init),
});

/** What Wren says when the model (and its fallback) declines. */
const DECLINED = "I can't help with that one. Ask me about your spending, plans, goals or groups.";

/** Keeps only screens the app knows, once each. */
function cleanActions(raw: unknown[]): AIActionName[] {
  const out: AIActionName[] = [];
  for (const item of raw) {
    const screen = (item as { screen?: unknown })?.screen;
    if (typeof screen === 'string' && (AI_ACTIONS as readonly string[]).includes(screen) && !out.includes(screen as AIActionName)) {
      out.push(screen as AIActionName);
    }
  }
  return out;
}

const FALLBACK = "Here's where to look.";

/** One reply, all at once: `{ reply, actions }`. */
aiRouter.post('/chat', aiLimiter, async (req, res) => {
  const userId = me(req);
  const params = await prepare(userId, body(req, chatInput));
  let message: Anthropic.Beta.Messages.BetaMessage;
  try {
    message = await anthropic().beta.messages.create(params);
  } catch (err) {
    wrenRequests.inc({ result: 'error' });
    logger.warn({ err: err instanceof Anthropic.APIError ? { status: err.status, message: err.message } : err }, 'anthropic error');
    throw unavailable('Wren is busy. Try again in a moment.');
  }
  await addUsage(userId, { input: message.usage?.input_tokens ?? 0, output: message.usage?.output_tokens ?? 0 }, false);
  wrenRequests.inc({ result: message.stop_reason === 'refusal' ? 'declined' : 'answered' });
  if (message.stop_reason === 'refusal') return void res.json({ reply: DECLINED, actions: [] });
  if (message.stop_reason === 'max_tokens') logger.warn({ userId }, 'wren reply hit max_tokens');
  const reply = message.content.flatMap((c) => (c.type === 'text' ? [c.text] : [])).join('').trim();
  const actions = cleanActions(message.content.flatMap((c) => (c.type === 'tool_use' && c.name === 'open_screen' ? [c.input] : [])));
  res.json({ reply: reply || (actions.length ? FALLBACK : ''), actions });
});

/**
 * The same, streamed as server-sent events so words appear as they're written:
 * `event: text` (data: {"text": "..."}) many times, then `event: done` (data: {"actions": [...]}),
 * or `event: error` (data: {"message": "..."}).
 */
aiRouter.post('/chat/stream', aiLimiter, async (req, res) => {
  const userId = me(req);
  const params = await prepare(userId, body(req, chatInput));
  let stream: AsyncIterable<Anthropic.Beta.Messages.BetaRawMessageStreamEvent>;
  try {
    stream = await anthropic().beta.messages.create({ ...params, stream: true });
  } catch (err) {
    wrenRequests.inc({ result: 'error' });
    logger.warn({ err: err instanceof Anthropic.APIError ? { status: err.status, message: err.message } : err }, 'anthropic error');
    throw unavailable('Wren is busy. Try again in a moment.');
  }
  res.status(200).set({ 'content-type': 'text/event-stream', 'cache-control': 'no-cache', connection: 'keep-alive' });
  res.flushHeaders();
  const send = (event: string, data: unknown) => res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);

  // Tool calls arrive as JSON in pieces, per content block.
  const toolJson = new Map<number, string>();
  let wroteText = false;
  let declined = false;
  // Input tokens come with message_start; message_delta carries the running output total.
  const used = { input: 0, output: 0 };
  try {
    for await (const event of stream) {
      if (event.type === 'message_start') {
        used.input = event.message?.usage?.input_tokens ?? used.input;
        used.output = event.message?.usage?.output_tokens ?? used.output;
      } else if (event.type === 'message_delta') {
        used.input = event.usage?.input_tokens ?? used.input;
        used.output = event.usage?.output_tokens ?? used.output;
        if (event.delta.stop_reason === 'refusal') declined = true;
      } else if (event.type === 'content_block_start' && event.content_block.type === 'tool_use') {
        toolJson.set(event.index, '');
      } else if (event.type === 'content_block_delta') {
        if (event.delta.type === 'text_delta' && event.delta.text) {
          wroteText = true;
          send('text', { text: event.delta.text });
        } else if (event.delta.type === 'input_json_delta' && toolJson.has(event.index)) {
          toolJson.set(event.index, toolJson.get(event.index)! + event.delta.partial_json);
        }
      }
    }
    wrenRequests.inc({ result: declined ? 'declined' : 'answered' });
    if (declined && !wroteText) {
      send('text', { text: DECLINED });
      send('done', { actions: [] });
      return;
    }
    const actions = cleanActions([...toolJson.values()].map((json) => { try { return JSON.parse(json); } catch { return null; } }));
    if (!wroteText && actions.length) send('text', { text: FALLBACK });
    send('done', { actions });
  } catch (err) {
    logger.warn({ err }, 'anthropic stream failed');
    send('error', { message: 'Wren stopped mid-answer. Try again.' });
  } finally {
    await addUsage(userId, used, true);
    res.end();
  }
});
