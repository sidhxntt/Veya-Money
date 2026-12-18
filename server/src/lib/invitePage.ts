/**
 * The page someone sees when they open an invite link without the app. It follows the app: the poured-chrome
 * ground of its question screens (Your investing, the money plan set-up), the group's own cover paint, white type,
 * the white button, near-black panels with a hairline. Nothing here needs a database or a login: what it shows is
 * the group's name and the invite's code.
 *
 * Two layouts. On a phone: one centred column under the app's mark, in the middle of the screen. On a computer
 * (900 px and wider): the mark top left, the group's cover filling the left of the window, and the button, the
 * steps and the code down the right.
 */

import { AVATARS } from './inviteAvatars.js';

const escape = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/** A group's cover paints, as in the app (deep, main, light, bright): Lagoon, Ember, Sky, Meadow. */
const PAINTS = [
  ['#06323A', '#19B6A2', '#E9F27C', '#FF7F5C'],
  ['#1C1014', '#D8321F', '#FFB347', '#F6E7D2'],
  ['#0A1A3C', '#2F6BFF', '#BFE6FF', '#F4F7FB'],
  ['#10231A', '#2F8F5B', '#CFE86B', '#F3EFE2'],
] as const;

const STYLE = `
  html,body{margin:0;background:radial-gradient(120% 55% at 85% 0,rgba(230,235,242,.07),transparent 60%),radial-gradient(90% 50% at 0 62%,rgba(230,235,242,.05),transparent 60%),#060607;background-attachment:fixed}
  #vm-bg{position:fixed;top:0;left:0;width:100%;height:100%;opacity:0;transition:opacity .6s}
  .vm{position:relative;box-sizing:border-box;min-height:100vh;min-height:100dvh;display:flex;flex-direction:column;justify-content:center;padding:28px 20px 36px;font:500 15px/1.45 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;color:#F5F5F7;-webkit-font-smoothing:antialiased}
  .vm *{box-sizing:border-box}
  .vm-in{width:100%;max-width:400px;margin:0 auto;display:flex;flex-direction:column;gap:14px}
  .vm-brand{display:flex;align-items:center;justify-content:center;gap:10px;margin:0 0 10px;font-size:19px;font-weight:700;letter-spacing:-.02em;color:#F5F5F7}
  .vm-mark{flex:none;display:block;width:44px;height:44px;border-radius:22.5%;overflow:hidden;box-shadow:0 0 0 1px rgba(255,255,255,.14)}
  .vm-side{display:contents}
  .vm-desk{display:none}
  .vm-cover{position:relative;display:flex;flex-direction:column;justify-content:flex-end;min-height:216px;padding:22px;border-radius:30px;overflow:hidden;box-shadow:inset 0 0 0 1px rgba(255,255,255,.14)}
  .vm-cover:before{content:"";position:absolute;inset:0;background:linear-gradient(rgba(0,0,0,.14),rgba(0,0,0,.38))}
  .vm-cover>*{position:relative}
  .vm-kicker{margin:0 0 6px;font-size:13px;color:rgba(255,255,255,.82)}
  .vm-name{margin:0;font-size:30px;line-height:1.12;font-weight:700;letter-spacing:-.01em;color:#fff;overflow-wrap:anywhere}
  .vm-line{margin:8px 0 0;font-size:14px;color:rgba(255,255,255,.82)}
  .vm-who{display:flex;flex-wrap:wrap;align-items:center;gap:6px 12px;margin-top:16px}
  .vm-faces{display:flex;align-items:center}
  .vm-faces span,.vm-faces svg{flex:none;display:block;width:48px;height:48px;margin-right:-14px;background-position:center;background-size:cover;background-repeat:no-repeat}
  .vm-faces>:last-child{margin-right:0}
  .vm-more{flex:none;margin-left:20px;font-size:13px;font-weight:600;color:rgba(255,255,255,.82)}
  .vm-count{font-size:14px;font-weight:600;color:#fff}
  .vm-btn{display:flex;align-items:center;justify-content:center;min-height:54px;padding:10px 20px;border-radius:999px;font-size:16px;font-weight:600;text-align:center;text-decoration:none}
  .vm-pill{color:#0A0A0C;background:#F5F5F7}
  .vm-ghost{color:#F5F5F7;background:#141416;box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}
  .vm-panel{padding:20px;border-radius:26px;background:#141416;box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}
  .vm-h{margin:0 0 12px;font-size:15px;font-weight:600;color:#F5F5F7}
  .vm-steps{margin:0;padding:0;list-style:none;display:flex;flex-direction:column;gap:10px}
  .vm-steps li{display:flex;align-items:flex-start;gap:12px;font-size:14px;color:#F5F5F7}
  .vm-n{flex:none;width:24px;height:24px;border-radius:50%;display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:600;color:#9A9AA2;box-shadow:inset 0 0 0 1px #34343A}
  .vm-steps span:last-child{padding-top:2px}
  .vm-rule{height:1px;margin:16px 0;background:#26262A}
  .vm-sub{margin:0 0 10px;font-size:13px;color:#9A9AA2}
  .vm-code{display:flex;flex-wrap:wrap;gap:6px}
  .vm-code b{flex:1 1 22px;max-width:36px;height:40px;border-radius:10px;display:flex;align-items:center;justify-content:center;background:#232326;font:600 17px/1 ui-monospace,"SF Mono",Menlo,monospace;color:#F5F5F7}
  .vm-copy{display:flex;align-items:center;justify-content:center;width:100%;min-height:48px;margin-top:12px;padding:10px 18px;border:0;border-radius:999px;font:600 15px/1.2 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;color:#0A0A0C;background:#F5F5F7;cursor:pointer}
  .vm-copy:focus-visible{outline:2px solid #F5F5F7;outline-offset:3px}
  .vm-code b{-webkit-user-select:all;user-select:all}
  .vm-gone{min-height:0;background:#141416}
  .vm-gone:before{display:none}
  .vm-gone .vm-name{font-size:24px}
  .vm-gone .vm-line{color:#9A9AA2}
  @media (min-width:900px){
  .vm{padding:40px}
  .vm-lone{max-width:520px}
  .vm-grid{max-width:1180px;display:grid;grid-template-columns:minmax(0,1.2fr) minmax(0,1fr);grid-template-rows:auto minmax(0,1fr);gap:24px 28px;min-height:min(760px,calc(100vh - 80px))}
  .vm-grid .vm-brand{grid-column:1/-1;justify-content:flex-start;margin:0;font-size:22px}
  .vm-grid .vm-mark{width:48px;height:48px}
  .vm-grid .vm-cover{min-height:0;padding:44px;border-radius:40px}
  .vm-grid .vm-kicker{margin-bottom:10px;font-size:17px}
  .vm-grid .vm-name{font-size:clamp(44px,5vw,76px)}
  .vm-grid .vm-line{margin-top:14px;font-size:19px}
  .vm-grid .vm-who{gap:8px 16px;margin-top:26px}
  .vm-grid .vm-faces span,.vm-grid .vm-faces svg{width:64px;height:64px;margin-right:-22px}
  .vm-grid .vm-more{margin-left:30px;font-size:16px}
  .vm-grid .vm-count{font-size:18px}
  .vm-grid .vm-side{display:flex;flex-direction:column;gap:16px;min-width:0}
  .vm-grid .vm-btn{min-height:66px;font-size:18px}
  .vm-grid .vm-desk{display:block;margin:0 6px;font-size:14px;color:#9A9AA2;text-align:center}
  .vm-grid .vm-panel{flex:1;display:flex;flex-direction:column;justify-content:center;padding:36px;border-radius:34px}
  .vm-grid .vm-h{margin-bottom:20px;font-size:22px}
  .vm-grid .vm-steps{gap:16px}
  .vm-grid .vm-steps li{gap:14px;font-size:17px}
  .vm-grid .vm-n{width:30px;height:30px;font-size:14px}
  .vm-grid .vm-steps span:last-child{padding-top:3px}
  .vm-grid .vm-rule{margin:26px 0}
  .vm-grid .vm-sub{margin-bottom:14px;font-size:15px}
  .vm-grid .vm-code{gap:10px}
  .vm-grid .vm-code b{flex:1 1 40px;max-width:64px;height:64px;border-radius:14px;font-size:26px}
  .vm-grid .vm-copy{min-height:56px;margin-top:16px;font-size:17px}
  }
`;

/** The app's mark: the sign-in board's ₹ in dots, white with a soft light, on the app's black (as the app icon,
 * `client/scripts/make_app_icon.py`). Drawn here, so the page loads nothing. */
const MARK = (() => {
  const rows = ['11111', '00010', '11111', '00010', '11100', '00110', '00011'];
  const pitch = 19, r = (pitch * 0.74) / 2, ox = (220 - 5 * pitch) / 2, oy = (220 - 7 * pitch) / 2;
  const dots = rows.flatMap((row, y) => [...row].flatMap((on, x) => (on === '1'
    ? [`<circle cx="${(ox + (x + 0.5) * pitch).toFixed(1)}" cy="${(oy + (y + 0.5) * pitch).toFixed(1)}" r="${r.toFixed(2)}"/>`] : []))).join('');
  return `<svg class="vm-mark" viewBox="0 0 220 220" aria-hidden="true"><defs><filter id="vm-halo" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="8.5"/></filter></defs><rect width="220" height="220" rx="49" fill="#0A0A0C"/><g fill="#fff"><g filter="url(#vm-halo)" opacity=".36">${dots}</g>${dots}</g></svg>`;
})();

/**
 * The ground: the app's poured chrome (`Design/Shaders/PouredChrome.metal`) in WebGL, under the same 86% shade its
 * question screens lay over it. Same noise, same studio, same clock; a finger dents it as in the app. Drawn small
 * and at 30 frames a second, still for someone who asked for less motion, and left to the page's plain dark ground
 * where WebGL isn't there.
 */
const GROUND = `(function(){
var c=document.getElementById('vm-bg');if(!c)return;
var g=c.getContext('webgl',{antialias:false,alpha:false});if(!g)return;
var F='precision highp float;uniform vec2 s;uniform float t;uniform vec3 q;'
+'float ha(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}'
+'float no(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*f*(f*(f*6.-15.)+10.);return mix(mix(ha(i),ha(i+vec2(1.,0.)),f.x),mix(ha(i+vec2(0.,1.)),ha(i+vec2(1.,1.)),f.x),f.y);}'
+'float fb(vec2 p){return .6*no(p)+.3*no(p*2.03+vec2(13.1,7.7))+.1*no(p*4.1+vec2(3.3,9.1));}'
+'float st(float a,float b,float x){float k=clamp((x-a)/(b-a),0.,1.);return k*k*(3.-2.*k);}'
+'float hi(vec2 p,vec2 m,float tt){vec2 w=p+1.1*vec2(fb(p*.8+vec2(0.,tt)),fb(p*.8+vec2(5.2,-tt*.8)));float h=fb(w*1.15+vec2(tt*.35,0.));float d=length(p-m);h-=q.z*.30*exp(-d*d/.05);h+=q.z*.03*sin(d*26.-t*6.)*exp(-d*2.6);return h;}'
+'float ro(vec3 r){float y=r.y;float v=.10+.40*st(-.9,.9,y);v+=1.25*st(.22,.40,y)*st(.88,.62,y);v*=1.-.22*st(.12,0.,abs(y+.03));v+=.6*st(.10,0.,abs(y+.46));v+=.22*st(.45,.95,abs(r.x));return v;}'
+'void main(){float asp=s.x/s.y;vec2 uv=gl_FragCoord.xy/s-.5;vec2 p=uv*vec2(asp,1.)*1.15;vec2 m=(q.xy-.5)*vec2(asp,1.)*1.15;float tt=t*.09;float e=.012;'
+'float h=hi(p,m,tt);vec3 n=normalize(vec3(h-hi(p+vec2(e,0.),m,tt),h-hi(p+vec2(0.,e),m,tt),e*.85));vec3 r=reflect(vec3(0.,0.,-1.),n);float v=ro(r);'
+'vec3 col=vec3(.902,.922,.949)*v;col*=mix(vec3(.80,.88,1.),vec3(1.),st(.1,.8,v));col=1.-exp(-col*1.35);col*=1.-.35*dot(uv,uv);col+=(ha(gl_FragCoord.xy)-.5)*.015;'
+'gl_FragColor=vec4(col*.14,1.);}';
function sh(k,src){var o=g.createShader(k);g.shaderSource(o,src);g.compileShader(o);return o}
var p=g.createProgram();g.attachShader(p,sh(g.VERTEX_SHADER,'attribute vec2 a;void main(){gl_Position=vec4(a,0.,1.);}'));g.attachShader(p,sh(g.FRAGMENT_SHADER,F));g.linkProgram(p);
if(!g.getProgramParameter(p,g.LINK_STATUS))return;
g.useProgram(p);g.bindBuffer(g.ARRAY_BUFFER,g.createBuffer());g.bufferData(g.ARRAY_BUFFER,new Float32Array([-1,-1,3,-1,-1,3]),g.STATIC_DRAW);
var a=g.getAttribLocation(p,'a');g.enableVertexAttribArray(a);g.vertexAttribPointer(a,2,g.FLOAT,false,0,0);
var uS=g.getUniformLocation(p,'s'),uT=g.getUniformLocation(p,'t'),uQ=g.getUniformLocation(p,'q');
var still=window.matchMedia&&matchMedia('(prefers-reduced-motion: reduce)').matches;
var clock=20,last=0,x=.5,y=.5,tx=.5,ty=.5,on=0,onT=0,going=false;
function fit(){var k=Math.min(1,window.devicePixelRatio||1)*.6;var w=Math.max(2,Math.round(c.clientWidth*k)),h=Math.max(2,Math.round(c.clientHeight*k));if(c.width!==w||c.height!==h){c.width=w;c.height=h}g.viewport(0,0,w,h)}
function draw(now){
if(last&&now-last<30&&!still){requestAnimationFrame(draw);return}
var dt=last?Math.min(.1,(now-last)/1000):1/30;last=now;
if(!still)clock+=dt;
var e=1-Math.exp(-dt*7);x+=(tx-x)*e;y+=(ty-y)*e;on+=(onT-on)*(1-Math.exp(-dt*(onT>on?6:2.2)));
fit();g.uniform2f(uS,c.width,c.height);g.uniform1f(uT,clock);g.uniform3f(uQ,x,y,still?0:on);g.drawArrays(g.TRIANGLES,0,3);c.style.opacity='1';
if(!still&&!document.hidden){requestAnimationFrame(draw)}else{going=false}}
function go(){if(going)return;going=true;last=0;requestAnimationFrame(draw)}
function aim(ev){var r=c.getBoundingClientRect();tx=(ev.clientX-r.left)/Math.max(1,r.width);ty=1-(ev.clientY-r.top)/Math.max(1,r.height);if(on<.02){x=tx;y=ty}onT=1}
function away(){onT=0}
window.addEventListener('pointerdown',aim,{passive:true});window.addEventListener('pointermove',aim,{passive:true});
window.addEventListener('pointerup',away,{passive:true});window.addEventListener('pointercancel',away,{passive:true});document.addEventListener('pointerleave',away);
window.addEventListener('resize',function(){if(still)go()});document.addEventListener('visibilitychange',function(){if(!document.hidden)go()});
go();
})();`;

export interface InvitePage {
  /** False for a link that has expired, been used, been reset, or never existed. */
  live: boolean;
  code: string;
  groupName?: string;
  colorIndex?: number;
  /** The App Store page, once the app is listed. Without it the page has no download button. */
  storeUrl?: string | null;
  /** The app's App Store id, for Safari's own banner ("Get", or "Open" straight into the invite). */
  storeId?: string | null;
  /** This page's own address, handed to the app when it's opened from Safari's banner. */
  pageUrl?: string | null;
  /** Who has joined, as avatars only: each one's avatar kind ("male", "female", anything else is the plain one).
   * No names: anyone with the link can open this page. */
  joined?: string[];
  /** The page's script runs under this nonce; the route sends the same one in its Content-Security-Policy. */
  nonce?: string;
}

/** The app's two avatars, as the ground of a class each. */
const FACES = `.vm-faces .vm-m{background-image:url("${AVATARS.male}")}.vm-faces .vm-f{background-image:url("${AVATARS.female}")}`;

/** The plain avatar, for someone with no picture of their own. */
const PLAIN = '<svg viewBox="0 0 44 44" aria-hidden="true"><circle cx="22" cy="22" r="14" fill="rgba(255,255,255,.22)"/><circle cx="22" cy="18.6" r="4.4" fill="#fff"/><path d="M13.8 30.2c1.3-3.9 4.4-5.8 8.2-5.8s6.9 1.9 8.2 5.8" fill="none" stroke="#fff" stroke-width="2.5" stroke-linecap="round"/></svg>';

/** Who's in already: up to six avatars and the count. Faces only, never a name. */
const who = (joined: string[]) => {
  if (joined.length === 0) return '';
  // The two pictures are in the page once, as the ground of a class (see `faces` below), however many wear them.
  const faces = joined.slice(0, 6).map((kind) => (kind === 'male' ? '<span class="vm-m"></span>'
    : kind === 'female' ? '<span class="vm-f"></span>' : PLAIN)).join('');
  const more = joined.length > 6 ? `<span class="vm-more">+${joined.length - 6}</span>` : '';
  const label = `${joined.length} joined`;
  return `\n<div class="vm-who" role="img" aria-label="${joined.length === 1 ? '1 person has joined' : `${joined.length} people have joined`}"><span class="vm-faces">${faces}</span>${more}<span class="vm-count">${label}</span></div>`;
};

/** The cover's paint: the group's four colours poured over each other. */
const cover = (index: number) => {
  const [deep, main, light, bright] = PAINTS[((index % PAINTS.length) + PAINTS.length) % PAINTS.length]!;
  return `background:radial-gradient(70% 60% at 92% 4%,${bright} 0,transparent 62%),radial-gradient(75% 65% at 6% 12%,${light} 0,transparent 60%),radial-gradient(120% 95% at 50% 108%,${deep} 0,transparent 68%),${main}`;
};

/**
 * "Copy the code": in another app's browser (WhatsApp, Instagram, Gmail) the button to open the app is often
 * blocked, so the code is what gets someone in (GP16). The clipboard where it's allowed, else a selected field.
 */
const COPY = `(function(){
var b=document.getElementById('vm-copy');if(!b)return;var code=b.getAttribute('data-code')||'';
function done(ok){b.textContent=ok?'Copied. Now open Veya Money':'Press and hold the code to copy it'}
function old(){var t=document.createElement('textarea');t.value=code;t.setAttribute('readonly','');t.style.position='fixed';t.style.opacity='0';
document.body.appendChild(t);t.select();t.setSelectionRange(0,code.length);var ok=false;try{ok=document.execCommand('copy')}catch(e){}document.body.removeChild(t);done(ok)}
b.addEventListener('click',function(){if(navigator.clipboard&&window.isSecureContext){navigator.clipboard.writeText(code).then(function(){done(true)},old)}else{old()}});
})();`;

export function invitePage({ live, code, groupName = 'a group', colorIndex = 0, storeUrl, storeId, pageUrl, joined = [], nonce }: InvitePage): string {
  // The title is what a link's preview shows in WhatsApp or iMessage: never the group's name (GP15).
  const title = live ? 'You\u2019re invited to a group on Veya Money' : 'This invite has expired';
  const body = live
    ? `<section class="vm-cover" style="${cover(colorIndex)}">
<p class="vm-kicker">You&#39;re invited to join</p>
<h1 class="vm-name">${escape(groupName)}</h1>
<p class="vm-line">Split expenses together on Veya Money.</p>${who(joined)}
</section>
<div class="vm-side">
<a class="vm-btn vm-pill" href="veyamoney://invite/${code}">Open in Veya Money</a>
${storeUrl ? `<a class="vm-btn vm-ghost" href="${escape(storeUrl)}">Get the app</a>\n` : ''}<p class="vm-desk">On a computer? Open this link on your iPhone, or type the code below in the app.</p>
<section class="vm-panel">
<h2 class="vm-h">New to Veya Money?</h2>
<ol class="vm-steps">
<li><span class="vm-n">1</span><span>Get the app and sign in.</span></li>
<li><span class="vm-n">2</span><span>Open this link again.</span></li>
<li><span class="vm-n">3</span><span>You&#39;re in the group, with your share of what&#39;s been added.</span></li>
</ol>
<div class="vm-rule"></div>
<p class="vm-sub">Or enter this code in the app: in Groups, tap Join with a code. Opened this inside WhatsApp, Instagram or Gmail? Copy the code, then open Veya Money.</p>
<div class="vm-code" aria-label="Invite code ${escape(code)}">${[...code].map((c) => `<b>${escape(c)}</b>`).join('')}</div>
<button type="button" class="vm-btn vm-copy" id="vm-copy" data-code="${escape(code)}">Copy the code</button>
</section>
</div>`
    : `<section class="vm-cover vm-gone">
<h1 class="vm-name">This invite has expired</h1>
<p class="vm-line">Ask whoever sent it for a new link.</p>
</section>`;
  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><meta name="theme-color" content="#000000">${live && storeId
    ? `\n<meta name="apple-itunes-app" content="app-id=${escape(storeId)}${pageUrl ? `, app-argument=${escape(pageUrl)}` : ''}">` : ''}
<title>${escape(title)}</title>
<style>${STYLE}${live && joined.length > 0 ? FACES : ''}</style></head>
<body><canvas id="vm-bg" aria-hidden="true"></canvas><main class="vm"><div class="vm-in ${live ? 'vm-grid' : 'vm-lone'}">
<p class="vm-brand">${MARK}<span>Veya Money</span></p>
${body}
</div></main>
<script${nonce ? ` nonce="${escape(nonce)}"` : ''}>${GROUND}${live ? COPY : ''}</script></body></html>`;
}
