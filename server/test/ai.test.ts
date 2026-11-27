import { afterEach, describe, expect, it, vi } from 'vitest';
import { config } from '../src/config.js';
import { api, signIn } from './helpers.js';

const saved = { ...config };
afterEach(() => {
  Object.assign(config, saved);
  vi.unstubAllGlobals();
});

const ask = { messages: [{ role: 'user', content: 'Am I on track with my goals?' }], context: { goals: [{ name: 'Goa', saved: 20000, target: 50000 }] } };

describe('Veya AI', () => {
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
      }), { status: 200 });
    }));
    const s = await signIn();
    const res = await api().post('/v1/ai/chat').set(s.auth).send(ask).expect(200);
    expect(res.body).toEqual({ reply: 'You have ₹20,000 of ₹50,000 for Goa.', actions: ['openGoals'] });
    expect(sent.model).toBe(config.AI_MODEL);
    expect(String(sent.system)).toContain('"Goa"');
    expect((sent.tools as { name: string }[])[0]!.name).toBe('open_screen');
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
    vi.stubGlobal('fetch', vi.fn(async () => new Response(new Blob([sse]).stream(), { status: 200 })));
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
