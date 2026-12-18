import { afterEach, describe, expect, it, vi } from 'vitest';
import { config } from '../src/config.js';
import { prisma } from '../src/lib/db.js';
import { api, signIn } from './helpers.js';

const saved = { ...config };
afterEach(() => {
  Object.assign(config, saved);
  vi.unstubAllGlobals();
});

const ask = { messages: [{ role: 'user', content: 'Am I on track with my goals?' }], context: { goals: [{ name: 'Goa', saved: 20000, target: 50000 }] } };

describe('Wren', () => {
  it('returns the reply and the screens Claude offered, dropping unknown ones', async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    let sent: Record<string, unknown> = {};
    vi.stubGlobal('fetch', vi.fn(async (_url: string, init: RequestInit) => {
      sent = JSON.parse(String(init.body));
      return new Response(JSON.stringify({
        content: [
          { type: 'text', text: 'You have ₹20,000 of ₹50,000 for Goa.' },
          { type: 'tool_use', name: 'open_screen', input: { screen: 'openGoals' } },
          { type: 'tool_use', name: 'open_screen', input: { screen: 'formatPhone' } },
        ],
      }), { status: 200, headers: { 'content-type': 'application/json' } });
    }));
    const s = await signIn();
    const res = await api().post('/v1/ai/chat').set(s.auth).send(ask).expect(200);
    expect(res.body).toEqual({ reply: 'You have ₹20,000 of ₹50,000 for Goa.', actions: ['openGoals'] });
    expect(sent.model).toBe(config.AI_MODEL);
    expect(String(sent.system)).toContain('"Goa"');
    expect((sent.tools as { name: string }[])[0]!.name).toBe('open_screen');
    // Short chat answers: low effort, room after thinking, Anthropic's fallback if the model declines.
    expect(sent).toMatchObject({ max_tokens: 2000, output_config: { effort: 'low' }, fallbacks: 'default' });
  });

  it('answers plainly when Claude declines', async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({
      content: [], stop_reason: 'refusal', usage: { input_tokens: 10, output_tokens: 0 },
    }), { status: 200, headers: { 'content-type': 'application/json' } })));
    const s = await signIn();
    const res = await api().post('/v1/ai/chat').set(s.auth).send(ask).expect(200);
    expect(res.body.actions).toEqual([]);
    expect(res.body.reply).toContain("can't help");
  });

  it('streams text as it arrives, then the actions', async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    const events = [
      { type: 'message_start' },
      { type: 'content_block_start', index: 0, content_block: { type: 'text' } },
      { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: 'You spent ' } },
      { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: '₹4,200 on food.' } },
      { type: 'content_block_start', index: 1, content_block: { type: 'tool_use' } },
      { type: 'content_block_delta', index: 1, delta: { type: 'input_json_delta', partial_json: '{"screen":' } },
      { type: 'content_block_delta', index: 1, delta: { type: 'input_json_delta', partial_json: '"openInsights"}' } },
      { type: 'message_stop' },
    ];
    const sse = events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join('');
    vi.stubGlobal('fetch', vi.fn(async () => new Response(new Blob([sse]).stream(), { status: 200, headers: { 'content-type': 'text/event-stream' } })));
    const s = await signIn();
    const res = await api().post('/v1/ai/chat/stream').set(s.auth).send(ask).expect(200);
    expect(res.headers['content-type']).toContain('text/event-stream');
    expect(res.text).toContain('event: text\ndata: {"text":"You spent "}');
    expect(res.text).toContain('event: done\ndata: {"actions":["openInsights"]}');
  });

  it('says it is busy when Anthropic fails', async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    vi.stubGlobal('fetch', vi.fn(async () => new Response('overloaded', { status: 529 })));
    const s = await signIn();
    await api().post('/v1/ai/chat').set(s.auth).send(ask).expect(503);
  });
});

describe('Wren daily cap', () => {
  const usage = (userId: string) => prisma.aiUsage.findMany({ where: { userId } });
  const reply = (input: number, output: number) => vi.fn(async () => new Response(JSON.stringify({
    content: [{ type: 'text', text: 'Looking good.' }], usage: { input_tokens: input, output_tokens: output },
  }), { status: 200, headers: { 'content-type': 'application/json' } }));

  it("counts each answer's tokens and stops for the day at the cap", async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    config.AI_DAILY_TOKENS = 2_000;
    const fetch = reply(700, 400);
    vi.stubGlobal('fetch', fetch);
    const s = await signIn();

    await api().post('/v1/ai/chat').set(s.auth).send(ask).expect(200);
    expect(await usage(s.userId)).toEqual([expect.objectContaining({ inputTokens: 700, outputTokens: 400 })]);
    await api().post('/v1/ai/chat').set(s.auth).send(ask).expect(200);
    const [row] = await usage(s.userId);
    expect(row).toMatchObject({ inputTokens: 1_400, outputTokens: 800 });
    // Today's date in India.
    expect(row!.day.toISOString().slice(0, 10)).toBe(new Date(Date.now() + 5.5 * 3600_000).toISOString().slice(0, 10));

    // 2,200 used ≥ 2,000: no more calls to Anthropic today, streamed or not.
    const capped = await api().post('/v1/ai/chat').set(s.auth).send(ask).expect(429);
    expect(capped.body.error).toEqual({ code: 'rate_limited', message: 'Wren has answered a lot today. Ask again after midnight, India time.' });
    await api().post('/v1/ai/chat/stream').set(s.auth).send(ask).expect(429);
    expect(fetch).toHaveBeenCalledTimes(2);

    // Someone else still has their own allowance.
    const other = await signIn();
    await api().post('/v1/ai/chat').set(other.auth).send(ask).expect(200);
  });

  it('counts streamed answers from message_start and message_delta', async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    const events = [
      { type: 'message_start', message: { usage: { input_tokens: 1_234, output_tokens: 1 } } },
      { type: 'content_block_start', index: 0, content_block: { type: 'text' } },
      { type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: 'On track.' } },
      { type: 'message_delta', delta: { stop_reason: 'end_turn' }, usage: { output_tokens: 56 } },
      { type: 'message_stop' },
    ];
    const sse = events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join('');
    vi.stubGlobal('fetch', vi.fn(async () => new Response(new Blob([sse]).stream(), { status: 200, headers: { 'content-type': 'text/event-stream' } })));
    const s = await signIn();
    const res = await api().post('/v1/ai/chat/stream').set(s.auth).send(ask).expect(200);
    expect(res.text).toContain('event: done');
    expect(await usage(s.userId)).toEqual([expect.objectContaining({ inputTokens: 1_234, outputTokens: 56 })]);
  });

  it('goes when the account is deleted', async () => {
    config.ANTHROPIC_API_KEY = 'test-key';
    vi.stubGlobal('fetch', reply(10, 5));
    const s = await signIn();
    await api().post('/v1/ai/chat').set(s.auth).send(ask).expect(200);
    expect(await usage(s.userId)).toHaveLength(1);
    await api().delete('/v1/me').set(s.auth).expect(200);
    expect(await usage(s.userId)).toHaveLength(0);
  });
});
