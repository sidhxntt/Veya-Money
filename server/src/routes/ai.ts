import { Router } from 'express';
import { z } from 'zod';
import { config } from '../config.js';
import { prisma } from '../lib/db.js';
import { badRequest, tooMany, unavailable } from '../lib/errors.js';
import { logger } from '../lib/logger.js';
import { body } from '../lib/validate.js';
import { me } from '../middleware/auth.js';
import { aiLimiter } from '../middleware/rateLimit.js';

export const aiRouter = Router();

/**
 * Screens Wren can offer a button for. The names match the app's `AIAction` cases;
 * the app ignores any it doesn't know yet.
 */
export const AI_ACTIONS = [
  'openGroups', 'openBudgets', 'openBills', 'openGoals', 'openPlan', 'openInvest', 'addGoal', 'openRecurring', 'openInsights',
] as const;
export type AIActionName = (typeof AI_ACTIONS)[number];

const SYSTEM = `You are Wren, the assistant inside Veya Money, an Indian personal-finance app.
Amounts are in Indian rupees; write them like ₹1,23,456 (Indian grouping).
Be brief and warm: two or three short sentences, or a short list when comparing.
Only use the numbers in the context you are given. If something isn't there, say you can't see it.
You may explain general ideas (what an emergency fund is, how equity differs from debt) and point to the
app's Invest tab, but never recommend specific funds, stocks or products, and never give tax or legal advice;
suggest a SEBI-registered adviser for those.
Always answer in text. When a screen in the app would help, also call open_screen once with it.`;

const TOOLS = [{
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
  context: z.record(z.unknown()).optional(),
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

async function request(userId: string, input: z.infer<typeof chatInput>, stream: boolean) {
  if (!config.ANTHROPIC_API_KEY) throw unavailable('Wren is not set up on this server');
  if (input.messages.at(-1)!.role !== 'user') throw badRequest('The last message must be from the user');
  if ((await tokensToday(userId)) >= config.AI_DAILY_TOKENS) throw tooMany('Wren has answered a lot today. Try again tomorrow.');
  const system = input.context ? `${SYSTEM}\n\nThe user's numbers (JSON):\n${JSON.stringify(input.context).slice(0, 12_000)}` : SYSTEM;
  return fetch('https://api.anthropic.com/v1/messages', {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-api-key': config.ANTHROPIC_API_KEY, 'anthropic-version': '2023-06-01' },
    body: JSON.stringify({ model: config.AI_MODEL, max_tokens: 600, system, messages: input.messages, tools: TOOLS, stream }),
    signal: AbortSignal.timeout(45_000),
  });
}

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
  const r = await request(userId, body(req, chatInput), false);
  if (!r.ok) {
    logger.warn({ status: r.status, body: await r.text().catch(() => '') }, 'anthropic error');
    throw unavailable('Wren is busy. Try again in a moment.');
  }
  const data = (await r.json()) as { content: { type: string; text?: string; name?: string; input?: unknown }[]; usage?: Usage };
  await addUsage(userId, { input: data.usage?.input_tokens ?? 0, output: data.usage?.output_tokens ?? 0 }, false);
  const reply = data.content.filter((c) => c.type === 'text').map((c) => c.text).join('').trim();
  const actions = cleanActions(data.content.filter((c) => c.type === 'tool_use' && c.name === 'open_screen').map((c) => c.input));
  res.json({ reply: reply || (actions.length ? FALLBACK : ''), actions });
});

/**
 * The same, streamed as server-sent events so words appear as they're written:
 * `event: text` (data: {"text": "..."}) many times, then `event: done` (data: {"actions": [...]}),
 * or `event: error` (data: {"message": "..."}).
 */
aiRouter.post('/chat/stream', aiLimiter, async (req, res) => {
  const userId = me(req);
  const r = await request(userId, body(req, chatInput), true);
  if (!r.ok || !r.body) {
    logger.warn({ status: r.status, body: await r.text().catch(() => '') }, 'anthropic error');
    throw unavailable('Wren is busy. Try again in a moment.');
  }
  res.status(200).set({ 'content-type': 'text/event-stream', 'cache-control': 'no-cache', connection: 'keep-alive' });
  res.flushHeaders();
  const send = (event: string, data: unknown) => res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);

  // Tool calls arrive as JSON in pieces, per content block.
  const toolJson = new Map<number, string>();
  let wroteText = false;
  // Input tokens come with message_start; message_delta carries the running output total.
  const used = { input: 0, output: 0 };
  try {
    for await (const event of anthropicEvents(r.body)) {
      if (event.type === 'message_start') {
        used.input = event.message?.usage?.input_tokens ?? used.input;
        used.output = event.message?.usage?.output_tokens ?? used.output;
      } else if (event.type === 'message_delta') {
        used.input = event.usage?.input_tokens ?? used.input;
        used.output = event.usage?.output_tokens ?? used.output;
      } else if (event.type === 'content_block_start' && event.content_block?.type === 'tool_use') {
        toolJson.set(event.index ?? 0, '');
      } else if (event.type === 'content_block_delta') {
        if (event.delta?.type === 'text_delta' && event.delta.text) {
          wroteText = true;
          send('text', { text: event.delta.text });
        } else if (event.delta?.type === 'input_json_delta' && toolJson.has(event.index ?? 0)) {
          toolJson.set(event.index ?? 0, toolJson.get(event.index ?? 0)! + (event.delta.partial_json ?? ''));
        }
      } else if (event.type === 'error') {
        throw new Error(event.error?.message ?? 'stream error');
      }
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

interface Usage { input_tokens?: number; output_tokens?: number }

interface StreamEvent {
  type: string;
  index?: number;
  content_block?: { type: string };
  delta?: { type: string; text?: string; partial_json?: string };
  /** On message_start. */
  message?: { usage?: Usage };
  /** On message_delta: totals so far. */
  usage?: Usage;
  error?: { message?: string };
}

/** Reads Anthropic's server-sent events into objects. */
export async function* anthropicEvents(stream: ReadableStream<Uint8Array>): AsyncGenerator<StreamEvent> {
  const decoder = new TextDecoder();
  let buffer = '';
  for await (const chunk of stream as unknown as AsyncIterable<Uint8Array>) {
    buffer += decoder.decode(chunk, { stream: true });
    let split: number;
    while ((split = buffer.indexOf('\n\n')) !== -1) {
      const block = buffer.slice(0, split);
      buffer = buffer.slice(split + 2);
      const data = block.split('\n').filter((l) => l.startsWith('data:')).map((l) => l.slice(5).trim()).join('');
      if (!data) continue;
      try { yield JSON.parse(data) as StreamEvent; } catch { /* keep-alive or partial line */ }
    }
  }
}

