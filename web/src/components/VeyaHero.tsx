// Construct Design · catena (its hero), made Veya Money's in the app's splash style. Its motion is tuned by hand:
// leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=catena

/**
 * VEYA MONEY · website hero, adapted from Construct Design's Catena
 *
 * The page is the app's splash: near-black with smoke set in type (glyph smoke), the system face, white pills.
 * Its object is a chain, every payment a link: a run of large glass links sweeps over the headline in a wide arc.
 * It is real 3D, raymarched in a fragment shader (raw WebGL, no library): each link a rounded oval of tinted glass,
 * its rims iridescent in the app's tints (orange where the chain enters, through pink to blue and teal where it
 * leaves), its edges dark as glass edges are, a soft studio reflected along every tube, the far wall and the links
 * behind seen through. Where there is no glass the smoke shows. The chain turns slowly about its own axis as one
 * object, every link a quarter turn from its neighbour, as a real chain hangs. A white-hot glare travels along it,
 * link to link: the rims flare as it passes, a bloom and a thin streak fall on the black, and the headline and the
 * dot chip catch the light when it crosses overhead. The pointer leans the chain by depth and pulls the glare to it.
 *
 *   <VeyaHero />
 *   <VeyaHero accent="#16868A" pace={0.8} />
 *
 * Props
 *   brand      the name                                          "Veya Money"
 *   headline   the two centred lines                             ["Every payment, linked.", "Money that logs itself."]
 *   lead       the small paragraph, top left
 *   accent     the small colour on arrows and glass, one of the app's tints   "#FF5A1F"
 *   href       where the white pills go                          "#download"
 *   pace       how fast the chain turns and the glare travels    1
 *   autoplay   the glare travels by itself                       true
 *   sound      a tiny tick on the buttons                        true
 *   still, stillPhone   the chain before WebGL draws, and without it (rendered from this shader, transparent)
 *
 * Fills its container's width; one screen tall (never under 640px). Under 700px of width it is recomposed in one
 * column: the chain hangs smaller in the upper half. Everything pauses off screen and in a hidden tab.
 * Reduced motion: one finished frame (the chain lit from above). Without WebGL the still is shown.
 * The sounds are silent before a first gesture and under html[data-cd-mute="1"].
 */

import { useEffect, useRef, useState, type CSSProperties, type MouseEvent } from "react";
import DotAmount from "./DotAmount";
import GlyphSmoke from "./GlyphSmoke";
import WrenDrop from "./WrenDrop";
import { MenuButton } from "./Menu";
import { SECTIONS } from "../site";

type Props = {
  brand?: string;
  headline?: [string, string];
  lead?: string;
  accent?: string;
  href?: string;
  pace?: number;
  autoplay?: boolean;
  sound?: boolean;
  still?: string;
  stillPhone?: string;
  /** opens the page's menu (the button shows on a phone, where the notch's links don't fit) */
  onMenu?: () => void;
};

/* the splash screen's board, lit dots under the headline */
const BOARD = [
  { label: "Logged itself today", text: "₹842" },
  { label: "Owed to you", text: "₹2,450" },
  { label: "Spent in November", text: "₹37,750" },
];

/* ------------------------------------------------------------------ the chain */
const NL = 7; // links in the shader; three to five are in the frame
const LE = 0.29, R1 = 0.24, R2 = 0.09; // a link: half its straight run, its bend, its tube (half the frame's height = 1)
const VERT = "attribute vec2 p;void main(){gl_Position=vec4(p,0.,1.);}";
const FRAG = `precision highp float;
uniform vec2 uRes;uniform float uS;
uniform vec3 uC[7];uniform mat3 uM[7];
uniform vec3 uArc;uniform vec2 uSpan;
uniform vec3 uG;uniform float uGI,uGU;
const float LE=.29,R1=.24,R2=.09;
vec3 pal(float u){
  u=clamp(u,0.,1.);
  vec3 a=vec3(1.,.42,.14),b=vec3(1.,.2,.2),c=vec3(.92,.1,.38),d=vec3(.25,.28,1.),e=vec3(.12,.66,.68);
  return u<.3?mix(a,b,u/.3):u<.5?mix(b,c,(u-.3)/.2):u<.7?mix(c,d,(u-.5)/.2):mix(d,e,clamp((u-.7)/.24,0.,1.));
}
float act[7];
float link(vec3 p){
  vec3 q=vec3(p.x,max(abs(p.y)-LE*uS,0.),p.z);
  return length(vec2(length(q.xy)-R1*uS,q.z))-R2*uS;
}
float map(vec3 p){
  float d=1e3;
  for(int i=0;i<7;i++){if(act[i]>.5){d=min(d,link(uM[i]*(p-uC[i])));}}
  return d;
}
vec3 nrm(vec3 p){vec2 e=vec2(1.,-1.)*.0011;return normalize(e.xyy*map(p+e.xyy)+e.yyx*map(p+e.yyx)+e.yxy*map(p+e.yxy)+e.xxx*map(p+e.xxx));}
float along(vec2 p){return clamp((atan(p.x-uArc.x,p.y-uArc.y)-uSpan.x)/(uSpan.y-uSpan.x),0.,1.);}
// a dark studio in broad, soft shapes: a long box overhead, a strip to the left, a glow from the floor
vec3 env(vec3 r,float u){
  float box=smoothstep(.38,.86,r.y)*smoothstep(1.05,.15,abs(r.x-.05));
  float side=smoothstep(.5,.96,-r.x*.92+r.y*.12)*smoothstep(-.5,.3,r.z);
  float low=smoothstep(-.45,-.95,r.y);
  return mix(pal(u+.05),vec3(1.),.62)*box*1.55+mix(pal(u-.12),vec3(1.),.35)*side*.62+pal(u-.16)*low*.3;
}
void main(){
  vec2 uv=(gl_FragCoord.xy-.5*uRes)/(.5*uRes.y);
  float any=0.;
  for(int i=0;i<7;i++){vec2 d=uv-uC[i].xy;float b=(LE+R1+R2)*uS*1.03;act[i]=dot(d,d)<b*b?1.:0.;any+=act[i];}
  vec3 col=vec3(0.);
  vec2 g=uv-uG.xy;float r2=dot(g,g),s2=uS*uS;
  vec3 gc=pal(uGU);
  float core=exp(-r2/(.0012*s2)),bloom=exp(-r2/(.04*s2))*.5+exp(-r2/(.5*s2))*.17;
  float streak=exp(-g.y*g.y/(.00022*s2))*exp(-g.x*g.x/(.4*s2))*.8;
  float rad=length(uv-uArc.xy)-uArc.z;
  float u0=along(uv);
  col+=pal(u0)*exp(-rad*rad/(.11*s2))*.06*smoothstep(0.,.06,u0)*smoothstep(1.,.94,u0);
  vec3 back=(vec3(1.)*core*1.1+mix(gc,vec3(1.),.35)*bloom+mix(gc,vec3(1.),.6)*streak)*uGI;
  if(any>.5){
    float z0=(LE+R1+R2)*uS*1.25+.35;
    vec3 ro=vec3(uv,z0),rd=vec3(0.,0.,-1.);
    float t=0.,tmax=2.*z0,sg=1.,tr=1.;
    vec3 acc=vec3(0.);int hits=0;float tin=0.;
    for(int i=0;i<112;i++){
      vec3 p=ro+rd*t;
      float d=map(p)*sg;
      if(d<.001){
        // land on the surface itself (three short steps): a hit taken a hair early or late is what draws rings at the bends
        t+=d;d=map(ro+rd*t)*sg;t+=d;d=map(ro+rd*t)*sg;t+=d;p=ro+rd*t;
        vec3 n=nrm(p);
        float ndv=abs(dot(n,rd)),x=1.-ndv;
        // the very edge of a tube turns away from the eye and goes dark, as glass does; it also leaves no stair steps
        float e=smoothstep(.02,.3,ndv);
        float fr=pow(x,3.),ed=pow(x,6.),wd=pow(x,1.6);
        float u=along(p.xy);
        vec3 nn=n*sg;
        vec3 rf=reflect(rd,nn);
        float film=u+.13*nn.y-.08*nn.x+.2*(wd-.35);
        vec3 c;
        if(sg>0.){
          float key=pow(max(dot(rf,normalize(vec3(.25,.8,.55))),0.),22.);
          c=(pal(film)*(wd*.42+fr*1.25+ed*3.4)+env(rf,u)*(.2+.8*fr)+mix(pal(u),vec3(1.),.7)*key*.8)*e;
        }else{
          // the far wall, seen through the near one: a second, softer rim inside the first
          c=(pal(film+.12)*(pow(x,2.2)*.8+ed*1.5)+env(rf,u)*.14)*e;
        }
        vec3 lp=uG+vec3(0.,0.,.42*uS)-p;float ld=length(lp);lp/=ld;
        float near=exp(-ld*ld/(.34*s2));
        float sp=pow(max(dot(rf,lp),0.),60.)*3.2+pow(max(dot(nn,lp),0.),3.)*.22;
        c+=(mix(pal(u),vec3(1.),.78)*(sp+fr*1.7+ed*3.)+vec3(1.)*ed*2.2)*e*near*uGI*(sg>0.?1.:.5);
        if(sg<0.){
          // the body: a faint colour that deepens with the thickness of glass the ray crossed
          float len=(t-tin)/uS;
          acc+=tr*pal(u+.04)*(1.-exp(-len*5.5))*(.085+.3*near*uGI);
          tr*=exp(-len*2.2);
        }else{tin=t;}
        acc+=tr*c;
        tr*=1.-.5*fr*e;
        sg=-sg;t+=.004;hits++;
        if(hits>=6||tr<.04)break;
      }else t+=max(d*.94,.0011);
      if(t>tmax)break;
    }
    col+=acc;
    back*=mix(1.,.5,clamp(float(hits)*.5,0.,1.));
  }
  col+=back;
  col=1.-exp(-col*1.15);
  // light on nothing: where the chain is not, the splash's smoke shows through (premultiplied)
  gl_FragColor=vec4(col,clamp(max(col.r,max(col.g,col.b))*1.25,0.,1.));
}`;

type Arc = { cx: number; cy: number; R: number; s: number; a0: number; a1: number; first: number; tilt: number };
/** Where the chain hangs for a frame of this shape. Units: half the height = 1, y up. */
const arcFor = (asp: number): Arc =>
  asp >= 1.05
    ? { cx: 0.3, cy: -0.77, R: 1.6, s: 1, a0: -1.75, a1: 0.98, first: -1.72, tilt: 0.2 }
    : { cx: 0.1, cy: -0.2, R: 0.8, s: 0.43, a0: -1.1, a1: 1.0, first: -1.22, tilt: 0.16 };

/** The links' places and turns for one frame: `roll` about the chain's own axis, `lean` from the pointer (-1…1). */
function pose(L: Arc, roll: number, lx: number, ly: number, C: Float32Array, M: Float32Array) {
  const pitch = 2 * (LE + R1 - R2) * 0.93 * L.s;
  const dA = 2 * Math.asin(pitch / (2 * L.R));
  const ax = L.tilt + ly * 0.12, ay = lx * 0.16;
  const cxr = Math.cos(ax), sxr = Math.sin(ax), cyr = Math.cos(ay), syr = Math.sin(ay);
  const px = L.cx, py = L.cy + L.R * 0.55;
  const rot = (x: number, y: number, z: number): [number, number, number] => {
    const y1 = y * cxr - z * sxr, z1 = y * sxr + z * cxr;
    return [x * cyr + z1 * syr, y1, -x * syr + z1 * cyr];
  };
  for (let i = 0; i < NL; i++) {
    const a = L.first + i * dA, sa = Math.sin(a), ca = Math.cos(a);
    const ph = roll + i * Math.PI * 0.5, cp = Math.cos(ph), sp = Math.sin(ph);
    const X = rot(cp * sa, cp * ca, sp), Y = rot(ca, -sa, 0), Z = rot(-sp * sa, -sp * ca, cp);
    const c = rot(L.cx + L.R * sa - px, L.cy + L.R * ca - py, 0);
    C[i * 3] = c[0] + px; C[i * 3 + 1] = c[1] + py; C[i * 3 + 2] = c[2];
    const o = i * 9;
    M[o] = X[0]; M[o + 1] = Y[0]; M[o + 2] = Z[0]; M[o + 3] = X[1]; M[o + 4] = Y[1]; M[o + 5] = Z[1]; M[o + 6] = X[2]; M[o + 7] = Y[2]; M[o + 8] = Z[2];
  }
}
/** The point of the chain at u (0 where it enters the frame, 1 where it leaves), leaned like the chain. */
function onArc(L: Arc, u: number, lx: number, ly: number): [number, number, number] {
  const a = L.a0 + (L.a1 - L.a0) * u, ax = L.tilt + ly * 0.12, ay = lx * 0.16;
  const x = L.R * Math.sin(a), y0 = L.R * Math.cos(a) - L.R * 0.55;
  const y = y0 * Math.cos(ax), z = y0 * Math.sin(ax);
  return [x * Math.cos(ay) + z * Math.sin(ay) + L.cx, y + L.cy + L.R * 0.55, -x * Math.sin(ay) + z * Math.cos(ay)];
}
const LOOP = 6.4, RUN = 4.6, T0 = 2.3; // one pass of the glare, its rest, and where the first frame is (overhead)
const ss = (x: number) => { const k = Math.max(0, Math.min(1, x)); return k * k * (3 - 2 * k); };
/** Where the glare is and how bright, by itself: it moves link to link, slowing on each one. */
function glareAt(T: number): [number, number] {
  const ph = ((T % LOOP) + LOOP) % LOOP;
  if (ph > RUN) return [1.04, 0];
  const x = (ph / RUN) * 5, i = Math.min(4, Math.floor(x)), f = x - i;
  return [-0.04 + 1.08 * ((i + f * 0.35 + ss(f) * 0.65) / 5), ss(ph / 0.55) * ss((RUN - ph) / 0.7)];
}

const Arrow = () => (
  <svg viewBox="0 0 16 16" aria-hidden="true" className="ctn-ar">
    <path d="M4.5 11.5 11.5 4.5M5.6 4.5h5.9v5.9" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
  </svg>
);

export default function VeyaHero({
  brand = "Veya Money",
  headline = ["Every payment, linked.", "Money that logs itself."],
  lead = "Every UPI, card and bank alert, logged the moment it lands.",
  accent = "#FF5A1F",
  href = "#download",
  pace = 1,
  autoplay = true,
  sound = true,
  still = "/design/websites/catena/chain.webp",
  stillPhone = "/design/websites/catena/chain-phone.webp",
  onMenu,
}: Props) {
  const root = useRef<HTMLElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const live = useRef({ pace, autoplay, sound });
  live.current = { pace, autoplay, sound };
  const [board, setBoard] = useState(0);
  /* on a phone the two cards at the foot are a stack: which one is in front */
  const [front, setFront] = useState(0);

  /* a tiny tick: silent before a first gesture, and when the page is muted */
  const audio = useRef<AudioContext | null>(null);
  const tick = (hz = 1400) => {
    if (!live.current.sound || typeof window === "undefined") return;
    if (document.documentElement.dataset.cdMute === "1") return;
    const nav = navigator as Navigator & { userActivation?: { hasBeenActive: boolean } };
    if (nav.userActivation && !nav.userActivation.hasBeenActive) return;
    try {
      const AC = window.AudioContext || (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!AC) return;
      const ctx = audio.current || (audio.current = new AC());
      if (ctx.state === "suspended") void ctx.resume();
      const o = ctx.createOscillator(), g = ctx.createGain(), t = ctx.currentTime;
      o.type = "sine"; o.frequency.setValueAtTime(hz, t); o.frequency.exponentialRampToValueAtTime(hz * 0.6, t + 0.05);
      g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(0.05, t + 0.006); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.055);
      o.connect(g); g.connect(ctx.destination); o.start(t); o.stop(t + 0.06);
    } catch { /* no sound is fine */ }
  };

  /* the chip's board turns to the next amount */
  useEffect(() => {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const id = window.setInterval(() => setBoard((b) => b + 1), 3200);
    return () => window.clearInterval(id);
  }, []);

  /* the stack turns to its other card on its own, on a phone only */
  useEffect(() => {
    const phone = window.matchMedia("(max-width: 700px)");
    const calm = window.matchMedia("(prefers-reduced-motion: reduce)");
    if (!phone.matches || calm.matches) return;
    const id = window.setTimeout(() => setFront((f) => 1 - f), 4600);
    return () => window.clearTimeout(id);
  }, [front]);
  /* a tap on the card behind brings it forward (its link waits until it is in front) */
  const toFront = (n: number) => (e: MouseEvent) => {
    if (front === n || !window.matchMedia("(max-width: 700px)").matches) return;
    e.preventDefault();
    tick(1500);
    setFront(n);
  };

  useEffect(() => {
    const hero = root.current, cv = canvas.current;
    if (!hero || !cv) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    let dead = false;

    /* ---- the chain in WebGL ---- */
    let gl: WebGLRenderingContext | null = null;
    const U: Record<string, WebGLUniformLocation | null> = {};
    const C = new Float32Array(NL * 3), M = new Float32Array(NL * 9);
    let W = 0, H = 0, L = arcFor(1.6);
    const size = () => {
      W = hero.offsetWidth; H = hero.offsetHeight;
      if (!W || !H) return;
      // as sharp as the screen shows it, never over 2200 px wide
      const on = hero.getBoundingClientRect().width || W;
      let k = Math.max(0.5, Math.min(window.devicePixelRatio || 1, 2) * Math.min(1, on / W));
      if (W * k > 2200) k = 2200 / W;
      const w = Math.max(2, Math.round(W * k)), h = Math.max(2, Math.round(H * k));
      if (cv.width !== w || cv.height !== h) { cv.width = w; cv.height = h; }
      L = arcFor(W / H);
    };
    const start = () => {
      // alpha: where there is no glass, the glyph smoke behind the canvas shows
      const g = cv.getContext("webgl", { alpha: true, premultipliedAlpha: true, antialias: false, powerPreference: "high-performance" });
      if (!g) return;
      const sh = (type: number, src: string) => { const s = g.createShader(type)!; g.shaderSource(s, src); g.compileShader(s); return s; };
      const pr = g.createProgram()!;
      g.attachShader(pr, sh(g.VERTEX_SHADER, VERT)); g.attachShader(pr, sh(g.FRAGMENT_SHADER, FRAG)); g.linkProgram(pr);
      if (!g.getProgramParameter(pr, g.LINK_STATUS)) return;
      g.useProgram(pr);
      g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer());
      g.bufferData(g.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), g.STATIC_DRAW);
      const loc = g.getAttribLocation(pr, "p");
      g.enableVertexAttribArray(loc); g.vertexAttribPointer(loc, 2, g.FLOAT, false, 0, 0);
      ["uRes", "uS", "uArc", "uSpan", "uG", "uGI", "uGU"].forEach((n) => { U[n] = g.getUniformLocation(pr, n); });
      U.uC = g.getUniformLocation(pr, "uC[0]"); U.uM = g.getUniformLocation(pr, "uM[0]");
      gl = g;
    };
    let T = T0, Tg = T0, age = 0, gu = 0.5, gi = 1, lx = 0, ly = 0, shown = false; // Tg: the glare's own clock (it waits overhead for the first three seconds)
    const ptr = { x: 0, y: 0, on: false, at: -1e9 };
    const draw = () => {
      const g = gl;
      if (!g || !W) return;
      pose(L, 0.5 + T * 0.24, lx, ly, C, M);
      const G = onArc(L, gu, lx, ly);
      g.viewport(0, 0, cv.width, cv.height);
      g.clearColor(0, 0, 0, 0); g.clear(g.COLOR_BUFFER_BIT);
      g.uniform2f(U.uRes, cv.width, cv.height); g.uniform1f(U.uS, L.s);
      g.uniform3fv(U.uC, C); g.uniformMatrix3fv(U.uM, false, M);
      g.uniform3f(U.uArc, L.cx, L.cy, L.R); g.uniform2f(U.uSpan, L.a0, L.a1);
      g.uniform3f(U.uG, G[0], G[1], G[2]); g.uniform1f(U.uGI, gi); g.uniform1f(U.uGU, gu);
      g.drawArrays(g.TRIANGLE_STRIP, 0, 4);
      if (!shown) { shown = true; hero.setAttribute("data-gl", "1"); }
    };

    let last = 0, raf = 0, seen = true, lastGl = -1;
    const frame = (dt: number, now: number) => {
      const P = live.current, quiet = reduced.matches;
      const s = (dt / 1000) * Math.max(0.2, P.pace);
      if (!quiet) { T += s; age += s; if (age > 3) Tg += s; }
      const hand = ptr.on && now - ptr.at < 6000 && !quiet;
      let tu = 0.5, ti = 1;
      if (!quiet) {
        if (hand) {
          const ux = (ptr.x - W / 2) / (H / 2), uy = -(ptr.y - H / 2) / (H / 2);
          tu = Math.max(0, Math.min(1, (Math.atan2(ux - L.cx, uy - L.cy) - L.a0) / (L.a1 - L.a0)));
          ti = 1;
        } else if (P.autoplay) [tu, ti] = glareAt(Tg);
        else { tu = 0.5; ti = 0.85; }
      }
      const k = quiet ? 1 : 1 - Math.exp(-dt / 1000 / (hand ? 0.16 : 0.07));
      // across the loop's seam (the glare is out) it jumps back to the start unseen
      if (!hand && gi < 0.02 && ti < 0.02) gu = tu; else gu += (tu - gu) * k;
      gi += (ti - gi) * k;
      const kl = quiet ? 1 : 1 - Math.exp(-dt / 1000 / 0.35);
      lx += ((hand ? (ptr.x / W) * 2 - 1 : 0) - lx) * kl; ly += ((hand ? (ptr.y / H) * 2 - 1 : 0) - ly) * kl;
      draw();
      // the light on the words when the glare is overhead
      const over = gi * Math.exp(-Math.pow((gu - 0.5) / 0.2, 2));
      const q = Math.round(over * 40);
      if (q !== lastGl) { lastGl = q; hero.style.setProperty("--gl", (q / 40).toFixed(3)); }
    };
    const loop = (now: number) => {
      raf = 0;
      const dt = last ? Math.min(50, now - last) : 16; last = now;
      frame(dt, now);
      kick();
    };
    const kick = () => {
      if (dead) return;
      if (reduced.matches) { T = Tg = T0; gu = 0.5; gi = 1; lx = ly = 0; frame(0, 0); return; }
      if (!raf && seen && !document.hidden) raf = requestAnimationFrame(loop);
      if ((!seen || document.hidden) && raf) { cancelAnimationFrame(raf); raf = 0; }
      if (!seen || document.hidden) last = 0;
    };
    size(); start(); kick();

    let rz = 0;
    const ro = typeof ResizeObserver !== "undefined" ? new ResizeObserver(() => { cancelAnimationFrame(rz); rz = requestAnimationFrame(() => { if (!dead) { size(); kick(); } }); }) : null;
    ro?.observe(hero);
    const vis = new IntersectionObserver(([e]) => { seen = e.isIntersecting; kick(); });
    vis.observe(hero);
    const onMove = (e: PointerEvent) => {
      if (e.pointerType === "touch") return;
      const b = hero.getBoundingClientRect(), k = b.width / (hero.offsetWidth || 1) || 1;
      ptr.x = (e.clientX - b.left) / k; ptr.y = (e.clientY - b.top) / k; ptr.on = true; ptr.at = performance.now();
    };
    const onLeave = () => { ptr.on = false; };
    const onLost = (e: Event) => { e.preventDefault(); gl = null; shown = false; hero.removeAttribute("data-gl"); };
    const onBack = () => { start(); kick(); };
    hero.addEventListener("pointermove", onMove); hero.addEventListener("pointerleave", onLeave);
    cv.addEventListener("webglcontextlost", onLost); cv.addEventListener("webglcontextrestored", onBack);
    document.addEventListener("visibilitychange", kick);
    reduced.addEventListener?.("change", kick);
    return () => {
      dead = true;
      cancelAnimationFrame(raf); cancelAnimationFrame(rz);
      ro?.disconnect(); vis.disconnect();
      hero.removeEventListener("pointermove", onMove); hero.removeEventListener("pointerleave", onLeave);
      cv.removeEventListener("webglcontextlost", onLost); cv.removeEventListener("webglcontextrestored", onBack);
      document.removeEventListener("visibilitychange", kick);
      reduced.removeEventListener?.("change", kick);
      hero.removeAttribute("data-gl");
      gl?.getExtension("WEBGL_lose_context")?.loseContext();
    };
  }, []);

  const down = () => {
    tick(1300);
    document.getElementById("logs-itself")?.scrollIntoView({ behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth", block: "start" });
  };
  const b = BOARD[board % BOARD.length];

  return (
    <section ref={root} className="ctn-root ctn-hero" aria-label={`${brand}: ${headline.join(" ")}`} style={{ "--ctn-acc": accent } as CSSProperties}>
      <style>{css}</style>
      <GlyphSmoke className="ctn-smoke" />
      <span className="ctn-calm" aria-hidden="true" />
      <img className="ctn-still ctn-wide" src={still} alt="" decoding="async" />
      <img className="ctn-still ctn-tall" src={stillPhone} alt="" decoding="async" />
      <canvas ref={canvas} className="ctn-gl" aria-hidden="true" />
      <header className="ctn-nav">
        <a className="ctn-logo" href="#top">{brand}</a>
        <nav className="ctn-notch" aria-label="Main">
          <svg viewBox="0 0 440 64" preserveAspectRatio="none" aria-hidden="true"><path d="M0 0h440l-28 49c-5 9-13 15-25 15H53c-12 0-20-6-25-15z" fill="#141416" /></svg>
          {SECTIONS.map(([l, to], i) => (
            <a key={l} href={to} data-on={i === 0 ? "1" : undefined}>{l}</a>
          ))}
        </nav>
        <div className="ctn-right">
          <a className="ctn-cta" href={href} onClick={() => tick(1700)}>Download<Arrow /></a>
          {onMenu ? <MenuButton className="ctn-menu" onOpen={onMenu} /> : null}
        </div>
      </header>
      <div className="ctn-lead">
        <p>{lead}</p>
        <a className="ctn-line" href="#logs-itself" onClick={() => tick(1500)}>How it works<Arrow /></a>
      </div>
      <h1 className="ctn-h1">{headline[0]}<br /><em>{headline[1]}</em></h1>
      <div className="ctn-chip">
        <DotAmount className="ctn-chip-amt" accounts={BOARD} index={board} label={false} minColumns={40} maxPitch={8} />
        <span key={board}>{b.label}</span>
      </div>
      <div className="ctn-stack" data-front={front}>
      <div className="ctn-glass" onClickCapture={toFront(0)}>
        <p>Your alerts are read on the<br />phone. Never sold, ever.</p>
        <a href="#promises" aria-label="How Veya keeps it private" onClick={() => tick(1500)}><Arrow /></a>
        <b>No bank <br />login, ever</b>
        <div><span>Bank SMS</span><span>Email</span><span>Apple Pay</span><i /></div>
      </div>
      <div className="ctn-new" onClickCapture={toFront(1)}>
        <span className="ctn-year"><i />Wren</span>
        <div>
          <p>Ask your money: &ldquo;Can I afford it this month?&rdquo;</p>
          <a href="#wren" onClick={() => tick(1500)}>See what's inside<span><Arrow /></span></a>
        </div>
        <WrenDrop className="ctn-wren" />
      </div>
      </div>
      <button type="button" className="ctn-down" onClick={down}>
        <span>scroll<br />down</span>
        <i><svg viewBox="0 0 16 16" aria-hidden="true"><path d="M4.5 4.5 8 8l3.5-3.5M4.5 8.5 8 12l3.5-3.5" fill="none" stroke="currentColor" strokeWidth="1.3" strokeLinecap="round" strokeLinejoin="round" /></svg></i>
      </button>
    </section>
  );
}

const css = `
.ctn-root{container-type:inline-size;position:relative;isolation:isolate;overflow:hidden;width:100%;height:var(--design-h,100svh);min-height:640px;
  --ctn-ground:#0A0A0C;--ctn-g2:#141416;--D:-apple-system,BlinkMacSystemFont,"SF Pro Display","Inter Tight",system-ui,sans-serif;
  background:var(--ctn-ground);color:#fff;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","Inter Tight",system-ui,sans-serif;line-height:1.35;-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}
/* its own ground rules, so it is the same page with or without a CSS reset under it */
.ctn-root,.ctn-root *,.ctn-root *::before,.ctn-root *::after{box-sizing:border-box}
:where(.ctn-root) button{font:inherit;color:inherit;letter-spacing:inherit;border:0;border-radius:0;background:none;margin:0;padding:0;cursor:pointer;text-align:inherit;-webkit-appearance:none;appearance:none}
:where(.ctn-root) :where(p,h1,header,aside,nav){margin:0;padding:0;font-weight:inherit}
:where(.ctn-root) :where(h1){font-size:inherit}
:where(.ctn-root) :where(img,canvas,svg){display:block;max-width:none}
:where(.ctn-root) :where(a){color:inherit;text-decoration:none}
:where(.ctn-root) b{font-weight:bolder}
:where(.ctn-root) :where(i,em){font-style:normal}
.ctn-root button:focus-visible,.ctn-root a:focus-visible{outline:2px solid #fff;outline-offset:3px}
.ctn-ar{width:1em;height:1em;flex:none}

/* ---------------------------------------------------------------- the ground: the splash's smoke, calmer where the words are */
.ctn-hero{--gl:.6}
.ctn-smoke{z-index:0}
.ctn-calm{position:absolute;inset:0;z-index:0;pointer-events:none;
  background:radial-gradient(42% 26% at 50% 44%,rgba(10,10,12,.82),rgba(10,10,12,.4) 60%,transparent 100%),radial-gradient(22% 30% at 10% 18%,rgba(10,10,12,.8),transparent 100%),linear-gradient(180deg,rgba(10,10,12,.5),transparent 18%,transparent 78%,rgba(10,10,12,.7))}
.ctn-still,.ctn-gl{position:absolute;inset:0;width:100%;height:100%;display:block;z-index:1}
.ctn-still{object-fit:cover;transition:opacity .45s ease}
.ctn-tall{display:none}
.ctn-gl{opacity:0;transition:opacity .45s ease}
.ctn-hero[data-gl="1"] .ctn-gl{opacity:1}
.ctn-hero[data-gl="1"] .ctn-still{opacity:0}

/* ---------------------------------------------------------------- the furniture */
.ctn-nav{position:absolute;inset:0 0 auto 0;height:4.5cqi;z-index:3}
.ctn-logo{position:absolute;left:2.7cqi;top:1.35cqi;font-family:var(--D);font-weight:700;font-size:1.3cqi;letter-spacing:-.02em}
.ctn-notch{position:absolute;left:50%;top:0;width:34cqi;height:4.45cqi;transform:translateX(-50%);display:flex;justify-content:center;align-items:flex-start;gap:1.75cqi;padding-top:1.42cqi}
.ctn-notch svg{position:absolute;inset:0;width:100%;height:100%}
.ctn-notch a{position:relative;font-size:1.12cqi;font-weight:500;letter-spacing:-.005em;padding-bottom:1.25cqi;color:rgba(255,255,255,.62);transition:color .2s;white-space:nowrap}
.ctn-notch a:hover{color:#fff}
.ctn-notch a[data-on]{color:#fff}
.ctn-notch a[data-on]::after{content:"";position:absolute;left:0;right:0;bottom:.05cqi;height:1px;background:#fff}
.ctn-right{position:absolute;right:2.7cqi;top:1.25cqi;display:flex;align-items:center;gap:1cqi}
.ctn-cta{display:inline-flex;align-items:center;gap:.7cqi;height:2.5cqi;padding:0 1cqi 0 1.1cqi;border-radius:2cqi;background:#fff;color:#0b0b0c;font-size:1.12cqi;font-weight:600;letter-spacing:-.005em;transition:transform .2s cubic-bezier(.3,1.4,.5,1)}
.ctn-cta .ctn-ar{color:var(--ctn-acc);font-size:1.25cqi}
.ctn-right .ctn-menu{display:none}
.ctn-stack{display:contents}
.ctn-cta:hover{transform:translateY(-1px)}
.ctn-cta:active,.ctn-line:active{transform:scale(.97)}
.ctn-lead{position:absolute;left:2.7cqi;top:11%;width:15.4cqi;z-index:2}
.ctn-lead p{font-size:1.16cqi;line-height:1.3;font-weight:500;letter-spacing:-.005em;color:rgba(255,255,255,.86)}
.ctn-line{display:inline-flex;align-items:center;gap:.8cqi;margin-top:1.4cqi;height:2.36cqi;padding:0 1.1cqi 0 1.3cqi;border:1px solid #fff;border-radius:2cqi;font-size:1.12cqi;font-weight:600;transition:background .2s,color .2s}
.ctn-line .ctn-ar{color:var(--ctn-acc)}
.ctn-line:hover{background:#fff;color:#000}
.ctn-h1{position:absolute;left:0;right:0;top:37%;text-align:center;font-family:var(--D);font-weight:700 !important;font-size:4.62cqi;line-height:1.07;letter-spacing:-.03em;z-index:2;pointer-events:none;
  text-shadow:0 0 calc(var(--gl)*3.2cqi) rgba(255,200,225,calc(var(--gl)*.55)),0 .1cqi 1.6cqi rgba(0,0,0,.55)}
/* the second voice, as on the splash: the same white, a step back */
.ctn-h1 em{color:rgba(255,255,255,.56)}
/* the splash's board: lit dots on the black, each with its soft light, the label under it, centred */
.ctn-chip{position:absolute;left:50%;top:56.4%;transform:translateX(-50%);z-index:2;width:15.4cqi;display:flex;flex-direction:column;align-items:center;color:#fff}
.ctn-chip-amt{margin:-.2cqi 0 -.4cqi}
.ctn-chip span{font-size:.94cqi;font-weight:500;color:rgba(255,255,255,.92);animation:ctn-rise .5s cubic-bezier(.2,.8,.2,1) both}
@keyframes ctn-rise{from{opacity:0;transform:translateY(.4cqi)}to{opacity:1;transform:none}}
.ctn-glass{position:absolute;left:2.7cqi;bottom:5.4%;width:16.2cqi;height:13.4cqi;z-index:2;border-radius:2.1cqi;border:1px solid rgba(255,255,255,.5);padding:1.9cqi 1.25cqi 0;overflow:hidden;
  background:radial-gradient(70% 90% at 92% 78%,color-mix(in srgb,var(--ctn-acc) 62%,transparent) 0,color-mix(in srgb,var(--ctn-acc) 22%,transparent) 38%,transparent 72%),rgba(14,14,16,.6);backdrop-filter:blur(14px);-webkit-backdrop-filter:blur(14px)}
.ctn-glass p{font-size:.8cqi;line-height:1.3;font-weight:500;color:rgba(255,255,255,.86)}
.ctn-glass>a{position:absolute;right:1.15cqi;top:1.2cqi;width:3.2cqi;height:3.2cqi;border-radius:50%;background:#fff;color:#0a0a0a;display:grid;place-items:center;font-size:1.25cqi;transition:transform .25s cubic-bezier(.3,1.4,.5,1)}
.ctn-glass>a:hover{transform:rotate(45deg)}
.ctn-glass>b{display:block;margin-top:1.3cqi;font-family:var(--D);font-weight:700;font-size:2.08cqi;line-height:1.05;letter-spacing:-.025em}
.ctn-glass>div{position:absolute;left:1.25cqi;right:1.25cqi;bottom:1.25cqi;display:flex;align-items:center;gap:.9cqi;font-size:.74cqi;font-weight:600}
.ctn-glass>div i{width:.9cqi;height:.9cqi;border-radius:50%;background:var(--ctn-acc);margin-left:auto}
.ctn-new{position:absolute;right:2.7cqi;bottom:5.4%;z-index:2;display:flex;align-items:flex-end;gap:2.4cqi}
.ctn-year{position:absolute;right:0;bottom:8.6cqi;display:inline-flex;align-items:center;gap:.4cqi;height:1.8cqi;padding:0 .72cqi;border:1px solid #fff;border-radius:1.4cqi;font-size:.98cqi;font-weight:600}
.ctn-year i{width:2.05cqi;height:1px;background:#fff}
.ctn-new p{width:10.4cqi;font-size:.98cqi;line-height:1.32;font-weight:500;color:rgba(255,255,255,.86)}
.ctn-new a{display:inline-flex;align-items:center;gap:.6cqi;margin-top:.62cqi;font-size:1.02cqi;font-weight:600}
.ctn-new a span{width:1.36cqi;height:1.36cqi;border-radius:50%;background:var(--ctn-acc);color:#fff;display:grid;place-items:center;font-size:.88cqi;transition:transform .25s cubic-bezier(.3,1.4,.5,1)}
.ctn-new a:hover span{transform:rotate(45deg)}
.ctn-wren{width:9.5cqi;height:6.1cqi;border-radius:1.25cqi;display:block;background:#0c0c0e;outline:1px solid rgba(255,255,255,.18);outline-offset:-1px}
.ctn-down{position:absolute;left:50%;bottom:4.4%;transform:translateX(-50%);z-index:2;display:flex !important;align-items:center;gap:.8cqi;font-size:.84cqi;line-height:1;font-weight:500;text-align:right !important}
.ctn-down i{width:3.5cqi;height:3.5cqi;border-radius:50%;border:1px solid #fff;display:grid;place-items:center;transition:background .2s,color .2s}
.ctn-down svg{width:1.6cqi;height:1.6cqi;animation:ctn-nod 1.8s cubic-bezier(.4,0,.2,1) infinite}
.ctn-down:hover i{background:#fff;color:#000}
@keyframes ctn-nod{0%,100%{transform:translateY(-.12cqi)}50%{transform:translateY(.16cqi)}}

/* ---------------------------------------------------------------- a phone: one column */
@container (max-width:700px){
  .ctn-wide{display:none}.ctn-tall{display:block}
  .ctn-nav{height:15cqi}
  .ctn-logo{left:5cqi;top:5.4cqi;font-size:4.6cqi}
  .ctn-notch,.ctn-down,.ctn-lead .ctn-line{display:none !important}
  .ctn-right{right:5cqi;top:3.9cqi;gap:2.4cqi}
  .ctn-right .ctn-menu{display:grid;width:9.4cqi;height:9.4cqi}
  .ctn-cta{height:9.4cqi;font-size:3.9cqi;gap:2cqi;padding:0 3.6cqi 0 4cqi;border-radius:6cqi}
  .ctn-cta .ctn-ar{font-size:4cqi}
  .ctn-lead{left:5cqi;right:5cqi;width:auto;top:auto;bottom:47cqi;text-align:center}
  .ctn-lead p{font-size:4.1cqi;line-height:1.35;max-width:74cqi;margin:0 auto}
  .ctn-h1{top:45%;padding:0 4cqi;font-size:8.4cqi;line-height:1.08}
  .ctn-chip{top:auto;bottom:61cqi;width:50cqi}
  .ctn-chip span{font-size:3.5cqi}
  /* the foot is a stack of two cards: privacy, then Wren; the one behind peeks over the top */
  .ctn-stack{display:block;position:absolute;left:5cqi;right:5cqi;bottom:5cqi;height:35cqi;z-index:2}
  .ctn-stack>.ctn-glass,.ctn-stack>.ctn-new{transform-origin:50% 0;transition:transform .62s cubic-bezier(.3,1.25,.5,1),opacity .45s ease,filter .45s ease}
  .ctn-stack[data-front="0"]>.ctn-glass,.ctn-stack[data-front="1"]>.ctn-new{z-index:2}
  .ctn-stack[data-front="0"]>.ctn-new,.ctn-stack[data-front="1"]>.ctn-glass{z-index:1;transform:translateY(-3.8cqi) scale(.92);opacity:.6;filter:brightness(.7);cursor:pointer}
  .ctn-glass{left:0;right:0;width:auto;bottom:0;height:100%;border-radius:6cqi;padding:4.4cqi 4.6cqi 0}
  .ctn-glass p{font-size:3.3cqi}
  .ctn-glass>a{right:3.6cqi;top:3.6cqi;width:11cqi;height:11cqi;font-size:4.4cqi}
  .ctn-glass>b{font-size:6.2cqi;margin-top:2.4cqi}.ctn-glass>b br{display:none}
  .ctn-glass>div{left:4.6cqi;right:4.6cqi;bottom:4cqi;font-size:3.1cqi;gap:3cqi}
  .ctn-glass>div i{width:3cqi;height:3cqi}
  /* Wren's card: its drop on the right, in Wren's blue */
  .ctn-new{display:block;left:0;right:0;top:0;bottom:0;border-radius:6cqi;border:1px solid rgba(255,255,255,.5);overflow:hidden;
    background:radial-gradient(70% 90% at 88% 70%,rgba(47,107,255,.5) 0,rgba(47,107,255,.16) 40%,transparent 72%),rgba(14,14,16,.6);backdrop-filter:blur(14px);-webkit-backdrop-filter:blur(14px)}
  .ctn-year{left:4.6cqi;right:auto;top:4.4cqi;bottom:auto;height:7cqi;padding:0 2.8cqi;gap:1.4cqi;border-radius:4cqi;font-size:3.5cqi}
  .ctn-year i{width:5cqi}
  .ctn-new>div{position:absolute;left:4.6cqi;bottom:4cqi;width:46cqi}
  .ctn-new p{width:auto;font-size:3.6cqi;line-height:1.3;color:#fff;font-weight:600}
  .ctn-new a{margin-top:2.6cqi;font-size:3.3cqi;gap:2cqi}
  .ctn-new a span{width:5.4cqi;height:5.4cqi;font-size:3cqi}
  .ctn-wren{position:absolute;right:1cqi;top:50%;width:40cqi;height:33cqi;margin-top:-16.5cqi;border-radius:0;background:none;outline:none}
}
@media (prefers-reduced-motion:reduce){
  .ctn-root *,.ctn-root *::before,.ctn-root *::after{animation:none !important;transition:none !important}
}
`;
