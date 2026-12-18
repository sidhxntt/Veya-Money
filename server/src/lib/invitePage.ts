/**
 * The page someone sees when they open an invite link without the app. It follows the Groups tab in the app:
 * black dotted ground, the group's own cover paint, white type, the white pill, near-black panels with a hairline.
 * Nothing here needs a database or a login: what it shows is the group's name and the invite's code.
 */

const escape = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/** A group's cover paints, as in the app (deep, main, light, bright): Lagoon, Ember, Sky, Meadow. */
const PAINTS = [
  ['#06323A', '#19B6A2', '#E9F27C', '#FF7F5C'],
  ['#1C1014', '#D8321F', '#FFB347', '#F6E7D2'],
  ['#0A1A3C', '#2F6BFF', '#BFE6FF', '#F4F7FB'],
  ['#10231A', '#2F8F5B', '#CFE86B', '#F3EFE2'],
] as const;

const STYLE = `
  html,body{margin:0;background:#000}
  .vm{box-sizing:border-box;min-height:100vh;padding:28px 20px 36px;background:#000 radial-gradient(circle at 4px 4px,#303034 .8px,transparent 1px) 0 0/8px 8px;font:500 15px/1.45 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;color:#F5F5F7;-webkit-font-smoothing:antialiased}
  .vm *{box-sizing:border-box}
  .vm-in{max-width:400px;margin:0 auto;display:flex;flex-direction:column;gap:14px}
  .vm-brand{margin:0 4px 4px;font-size:15px;font-weight:600;color:#9A9AA2}
  .vm-cover{position:relative;display:flex;flex-direction:column;justify-content:flex-end;min-height:216px;padding:22px;border-radius:30px;overflow:hidden;box-shadow:inset 0 0 0 1px rgba(255,255,255,.14)}
  .vm-cover:before{content:"";position:absolute;inset:0;background:linear-gradient(rgba(0,0,0,.14),rgba(0,0,0,.38))}
  .vm-cover>*{position:relative}
  .vm-kicker{margin:0 0 6px;font-size:13px;color:rgba(255,255,255,.82)}
  .vm-name{margin:0;font-size:30px;line-height:1.12;font-weight:700;letter-spacing:-.01em;color:#fff;overflow-wrap:anywhere}
  .vm-line{margin:8px 0 0;font-size:14px;color:rgba(255,255,255,.82)}
  .vm-btn{display:flex;align-items:center;justify-content:center;min-height:54px;padding:10px 20px;border-radius:999px;font-size:16px;font-weight:600;text-align:center;text-decoration:none}
  .vm-pill{color:#0A0A0C;background:radial-gradient(80px 80px at 50% 0,#fff 0,#fff 55%,#DBDBDB 100%);box-shadow:0 0 13px rgba(255,255,255,.42),0 10px 11px rgba(0,0,20,.7),inset 0 0 0 1px rgba(255,255,255,.55)}
  .vm-ghost{color:#F5F5F7;background:#141416;box-shadow:inset 0 0 0 1px rgba(255,255,255,.14)}
  .vm-panel{padding:20px;border-radius:26px;background:#141416;box-shadow:inset 0 0 0 1px rgba(255,255,255,.14)}
  .vm-h{margin:0 0 12px;font-size:15px;font-weight:600;color:#F5F5F7}
  .vm-steps{margin:0;padding:0;list-style:none;display:flex;flex-direction:column;gap:10px}
  .vm-steps li{display:flex;align-items:flex-start;gap:12px;font-size:14px;color:#F5F5F7}
  .vm-n{flex:none;width:24px;height:24px;border-radius:50%;display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:600;color:#9A9AA2;box-shadow:inset 0 0 0 1px #34343A}
  .vm-steps span:last-child{padding-top:2px}
  .vm-rule{height:1px;margin:16px 0;background:#26262A}
  .vm-sub{margin:0 0 10px;font-size:13px;color:#9A9AA2}
  .vm-code{display:flex;flex-wrap:wrap;gap:6px}
  .vm-code b{flex:1 1 22px;max-width:36px;height:40px;border-radius:10px;display:flex;align-items:center;justify-content:center;background:#232326;font:600 17px/1 ui-monospace,"SF Mono",Menlo,monospace;color:#F5F5F7}
  .vm-gone{min-height:0;background:#141416}
  .vm-gone:before{display:none}
  .vm-gone .vm-name{font-size:24px}
  .vm-gone .vm-line{color:#9A9AA2}
`;

export interface InvitePage {
  /** False for a link that has expired, been used, been reset, or never existed. */
  live: boolean;
  code: string;
  groupName?: string;
  colorIndex?: number;
  /** The App Store page, once the app is listed. Without it the page has no download button. */
  storeUrl?: string | null;
}

/** The cover's paint: the group's four colours poured over each other. */
const cover = (index: number) => {
  const [deep, main, light, bright] = PAINTS[((index % PAINTS.length) + PAINTS.length) % PAINTS.length]!;
  return `background:radial-gradient(70% 60% at 92% 4%,${bright} 0,transparent 62%),radial-gradient(75% 65% at 6% 12%,${light} 0,transparent 60%),radial-gradient(120% 95% at 50% 108%,${deep} 0,transparent 68%),${main}`;
};

export function invitePage({ live, code, groupName = 'a group', colorIndex = 0, storeUrl }: InvitePage): string {
  const title = live ? `Join ${groupName} on Veya Money` : 'This invite has expired';
  const body = live
    ? `<section class="vm-cover" style="${cover(colorIndex)}">
<p class="vm-kicker">You&#39;re invited to join</p>
<h1 class="vm-name">${escape(groupName)}</h1>
<p class="vm-line">Split expenses together on Veya Money.</p>
</section>
<a class="vm-btn vm-pill" href="veyamoney://invite/${code}">Open in Veya Money</a>
${storeUrl ? `<a class="vm-btn vm-ghost" href="${escape(storeUrl)}">Get the app</a>\n` : ''}<section class="vm-panel">
<h2 class="vm-h">New to Veya Money?</h2>
<ol class="vm-steps">
<li><span class="vm-n">1</span><span>Get the app and sign in.</span></li>
<li><span class="vm-n">2</span><span>Open this link again.</span></li>
<li><span class="vm-n">3</span><span>You&#39;re in the group, with your share of what&#39;s been added.</span></li>
</ol>
<div class="vm-rule"></div>
<p class="vm-sub">Or enter this code in the app, under Have an invite code?</p>
<div class="vm-code" aria-label="Invite code ${escape(code)}">${[...code].map((c) => `<b>${escape(c)}</b>`).join('')}</div>
</section>`
    : `<section class="vm-cover vm-gone">
<h1 class="vm-name">This invite has expired</h1>
<p class="vm-line">Ask whoever sent it for a new link.</p>
</section>`;
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><meta name="theme-color" content="#000000">
<title>${escape(title)}</title>
<style>${STYLE}</style></head>
<body><main class="vm"><div class="vm-in">
<p class="vm-brand">Veya Money</p>
${body}
</div></main></body></html>`;
}
