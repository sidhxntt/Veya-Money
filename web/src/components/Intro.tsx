// The site's opening: the app icon, made of light, opens out onto the glass chain. Its motion is tuned by hand:
// leave the timings.

/**
 * VEYA MONEY · the opening
 *
 * Black. The app icon gathers in the middle, drawn in some twelve thousand points of light: the ₹'s dots with
 * their soft light, and the faint edge of its square (the same design as the home screen icon,
 * client/scripts/make_app_icon.py). It settles, holds a breath, then opens out from its edge inward: dots that
 * sat side by side leave together, so it goes in ribbons, drawing back a touch, then spiralling round the middle,
 * lifting toward the eye and warming from the icon's white into the chain's light as they go. Each lands on the
 * hero's glass chain, on the surface of a link, and turns with it (lib/chain.ts: the same shape and turn the
 * hero draws). A light runs once along the chain, the black lifts, the dots give way to the glass, and the hero's
 * words come up after it, one after another. About three and a half seconds.
 *
 * Drawn on the GPU (WebGL 2): the points, then the same points again at half size, blurred, laid under them
 * for their glow. Once a visit (sessionStorage), never with reduced motion, never on /legal; no WebGL 2, no
 * opening. A tap, a scroll or a key skips it. index.html sets html[data-intro] and html[data-opening] before
 * anything paints: the first keeps the page under the black until this canvas has drawn, the second holds the
 * hero's words back (styles.css) until it lets them in.
 *
 *   <Intro />
 */

import { useEffect, useRef, useState } from "react";
import { LE, NL, PAL, R1, R2, T0, arcFor, pose, rollAt } from "../lib/chain";

const KEY = "veya.intro.seen";

/* the clock, in seconds */
const ARRIVE = 1.0; // the icon gathers
const LEAVE = 1.05; // its edge lets go
const SPREAD = 0.42; // and its middle, this long after
const FLIGHT = 1.15; // each dot's way to the chain, give or take a tenth
const GLARE = [2.3, 3.15]; // the light runs along the chain
const GROUND_OUT = [2.55, 3.2]; // the black lifts
const DOTS_OUT = [2.95, 3.6]; // the dots give way to the glass
const WORDS = 2.6; // the hero's words start up
const END = 3.65;
const SKIP = 0.3; // a tap fades what's left this fast

const clamp = (t: number) => (t < 0 ? 0 : t > 1 ? 1 : t);
const smooth = (t: number) => {
  t = clamp(t);
  return t * t * (3 - 2 * t);
};
const span = (t: number, [a, b]: number[]) => (t - a) / (b - a);
const f = (n: number) => n.toFixed(3);

const POINTS_VS = `#version 300 es
precision highp float;
layout(location = 0) in vec4 aIcon;   // where it sits in the icon (half the square = 1, y up), how far in from the edge (0 rim … 1 middle), its light
layout(location = 1) in vec4 aGoal;   // its link (-1: dust), how far along the link, how far round the tube, a seed
uniform vec2 uView;                    // the window, css px
uniform vec4 uHero;                    // the hero's box: left, top, width, height
uniform float uDpr, uSize, uT, uIcon, uFade, uGlareU, uGlareI, uS;
uniform vec3 uC[${NL}];
uniform mat3 uM[${NL}];
uniform vec3 uArc;
uniform vec2 uSpan;
out vec3 vCol;

const float PI = 3.14159265;
const float LE = ${f(LE)}, R1 = ${f(R1)}, R2 = ${f(R2)};
${PAL}

float rnd(float x) { return fract(sin(x * 12.9898) * 43758.5453); }
vec2 swirl(vec2 p, float t) {
  return vec2(sin(p.y * 1.7 + t) + cos(p.x * 2.1 - t * 0.7), sin(p.x * 1.3 - t * 0.8) + cos(p.y * 1.9 + t * 0.6)) * 0.5;
}
// a place on the hero's chain (half its height = 1, y up) and where that is in the window
vec2 toWindow(vec3 w) { return vec2(uHero.x + uHero.z * 0.5 + w.x * uHero.w * 0.5, uHero.y + uHero.w * 0.5 - w.y * uHero.w * 0.5); }
vec3 onLink(int i, float s, float round) {
  // the link's centre line, s of the way round: up one straight, over the top bend, down, round the bottom
  float straight = 2.0 * LE, bend = PI * R1, d = s * (2.0 * straight + 2.0 * bend);
  vec2 c, n;
  if (d < straight) { c = vec2(R1, -LE + d); n = vec2(1.0, 0.0); }
  else if (d < straight + bend) { float a = (d - straight) / R1; n = vec2(cos(a), sin(a)); c = vec2(0.0, LE) + n * R1; }
  else if (d < 2.0 * straight + bend) { c = vec2(-R1, LE - (d - straight - bend)); n = vec2(-1.0, 0.0); }
  else { float a = PI + (d - 2.0 * straight - bend) / R1; n = vec2(cos(a), sin(a)); c = vec2(0.0, -LE) + n * R1; }
  float a2 = round * 2.0 * PI;
  vec3 local = vec3(c + n * cos(a2) * R2, sin(a2) * R2) * uS;
  return uC[i] + transpose(uM[i]) * local;
}

void main() {
  float seed = aGoal.w;
  float s2 = rnd(seed * 7.31 + 1.7), s3 = rnd(seed * 3.17 + 2.9);
  vec2 mid = uView * 0.5;
  bool dust = aGoal.x < -0.5;

  // the icon: the whole of it easing down to size as it comes in, its dots drawing together on one long ease-out
  float arrive = clamp((uT - s2 * 0.18) / ${f(ARRIVE)}, 0.0, 1.0);
  float settled = 1.0 - pow(1.0 - arrive, 4.0);
  vec2 drift = vec2(cos(s3 * 6.283), sin(s3 * 6.283)) * (1.0 - settled) * uIcon * 0.22;
  vec2 icon = mid + vec2(aIcon.x, -aIcon.y) * uIcon * 0.5 * (1.0 + (1.0 - settled) * 0.16) + drift;

  // the way out: from the rim inward, each at its own pace; slow away, fastest past half way, easing home
  float sway = sin(atan(aIcon.y, aIcon.x) * 2.0 + aIcon.z * 3.0);
  float leave = ${f(LEAVE)} + pow(aIcon.z, 0.8) * ${f(SPREAD)} + s2 * 0.06;
  float t = clamp((uT - leave) / (${f(FLIGHT)} * (0.92 + 0.1 * sway + 0.14 * s3)), 0.0, 1.0);
  float away = pow(t, 2.6), home = pow(1.0 - t, 1.7);
  float e = away / (away + home + 1e-6);

  vec2 goal;
  float u, front = 1.0;
  if (!dust) {
    vec3 w = onLink(int(aGoal.x + 0.5), aGoal.y, aGoal.z);
    goal = toWindow(w);
    u = clamp((atan(w.x - uArc.x, w.y - uArc.y) - uSpan.x) / (uSpan.y - uSpan.x), 0.0, 1.0);
    front = smoothstep(-0.32, 0.32, w.z);
  } else {
    vec2 dir = normalize(vec2(aIcon.x, -aIcon.y) + vec2(s2 - 0.5, s3 - 0.5) * 0.7 + 1e-4);
    goal = mid + dir * (0.3 + 0.7 * s3) * length(uView) * 0.55 + vec2(0.0, -80.0 * s2);
    u = s2;
  }

  // round the middle, the way the chain turns: it draws back a touch, swings round, out past its place and in
  vec2 p0 = icon - mid, p1 = goal - mid;
  float a0 = atan(p0.y, p0.x), a1 = atan(p1.y, p1.x);
  float most = 1.05 + 0.75 * aIcon.z;
  float turn = mod(a1 - a0 - most + PI, 2.0 * PI) + most - PI;
  float back = sin(PI * clamp(t * 2.5, 0.0, 1.0));
  float crest = sin(PI * e);
  float a = a0 + turn * e - 0.1 * back;
  float r = mix(length(p0), length(p1), pow(e, 1.35)) * (1.0 - 0.07 * back) + crest * uIcon * (0.28 + 0.4 * s3);
  vec2 pos = mid + vec2(cos(a), sin(a)) * r;
  // the air it crosses moves too, and carries neighbours the same way
  pos += swirl(pos / 170.0 + 7.0, uT * 0.7) * 22.0 * crest;

  // its light: the icon's white, warming in flight, the chain's colour once home, lit from the front
  vec3 tone = dust ? mix(vec3(1.0, 0.38, 0.12), vec3(1.0, 0.72, 0.45), s3) : mix(pal(u), vec3(1.0), 0.22);
  float land = dust ? 0.4 * (1.0 - smoothstep(0.55, 1.0, e)) : 0.38 + 0.8 * front;
  vec3 col = mix(vec3(1.0, 0.97, 0.93) * aIcon.w, tone * land, smoothstep(0.05, 0.5, e));
  col += tone * crest * 0.55;
  if (!dust) col += mix(tone, vec3(1.0), 0.55) * exp(-pow((u - uGlareU) / 0.07, 2.0)) * uGlareI * smoothstep(0.85, 1.0, e) * 2.4;
  // only some of the ₹'s points draw the icon, so its dots stay crisp; the rest join on the way out
  float draws = aIcon.w > 0.5 ? step(s3, 0.15) : 1.0;
  col *= mix(draws, 1.0, smoothstep(0.08, 0.45, e));
  col *= smoothstep(0.0, 0.6, arrive) * uFade;
  // a breath on the hold
  col *= 1.0 + 0.18 * sin(uT * 5.0 + s2 * 6.283) * (1.0 - e) * smoothstep(0.7, 1.0, arrive);

  float size = mix(1.5, dust ? 1.3 : mix(1.25, 2.3, front), smoothstep(0.0, 1.0, e)) * (1.0 + 1.3 * crest);
  vCol = col;
  gl_Position = vec4(pos / uView * vec2(2.0, -2.0) + vec2(-1.0, 1.0), 0.0, 1.0);
  gl_PointSize = max(size * uSize * uDpr, 1.0);
}`;

const POINTS_FS = `#version 300 es
precision mediump float;
in vec3 vCol;
out vec4 o;
void main() {
  float d = length(gl_PointCoord - 0.5) * 2.0;
  vec3 c = vCol * (1.0 - smoothstep(0.35, 1.0, d));
  o = vec4(c, max(c.r, max(c.g, c.b)));
}`;

const SCREEN_VS = `#version 300 es
out vec2 uv;
void main() {
  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
  uv = p;
  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}`;

const BLUR_FS = `#version 300 es
precision mediump float;
in vec2 uv;
uniform sampler2D uTex;
uniform vec2 uStep;
out vec4 o;
void main() {
  vec4 c = texture(uTex, uv) * 0.227027;
  c += (texture(uTex, uv + uStep * 1.3846) + texture(uTex, uv - uStep * 1.3846)) * 0.3162162;
  c += (texture(uTex, uv + uStep * 3.2308) + texture(uTex, uv - uStep * 3.2308)) * 0.0702703;
  o = c;
}`;

/* the page's black under the glow; where the black has lifted, only the glow's own light covers the page */
const COMPOSE_FS = `#version 300 es
precision mediump float;
in vec2 uv;
uniform sampler2D uTex;
uniform float uGround, uGain;
out vec4 o;
void main() {
  vec3 g = texture(uTex, uv).rgb * uGain;
  vec3 c = vec3(0.039, 0.039, 0.047) * uGround + g;
  o = vec4(c, max(uGround, max(g.r, max(g.g, g.b))));
}`;

/** The icon's ₹, the sign-in board's: five dots wide, seven tall (as make_app_icon.py draws it). */
const R5 = ["11111", "00010", "11111", "00010", "11100", "00110", "00011"];

/** The points: where each sits in the icon, and where it goes. */
function points(scale: number, links: number[]) {
  let seed = 11;
  const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const icon: number[] = [];
  const goal: number[] = [];
  let n = 0;
  const add = (x: number, y: number, light: number) => {
    const inward = Math.max(0, 1 - Math.hypot(x, y) / 1.3);
    icon.push(x, y, inward, light);
    const toChain = links.length > 0 && rand() < 0.84;
    goal.push(toChain ? links[Math.floor(rand() * links.length)] : -1, rand(), rand(), (n++ % 9973) * 0.731 + rand());
  };
  // in the icon's own units: its 220-pt design, half the square = 1
  const pitch = 19 / 110;
  const dot = pitch * 0.74;
  R5.forEach((row, r) =>
    [...row].forEach((c, col) => {
      if (c !== "1") return;
      const cx = (col + 0.5 - 2.5) * pitch;
      const cy = -(r + 0.5 - 3.5) * pitch;
      // the dot, filled
      for (let i = 0; i < Math.round(330 * scale); i++) {
        const a = rand() * Math.PI * 2;
        const d = Math.sqrt(rand()) * dot * 0.5;
        add(cx + Math.cos(a) * d, cy + Math.sin(a) * d, 0.72 + rand() * 0.3);
      }
      // its soft light
      for (let i = 0; i < Math.round(70 * scale); i++) {
        const a = rand() * Math.PI * 2;
        const d = dot * (0.5 + Math.abs(rand() + rand() - 1) * 0.9);
        add(cx + Math.cos(a) * d, cy + Math.sin(a) * d, 0.1 + rand() * 0.08);
      }
    }),
  );
  // the faint edge of its square (iOS's corner: about 22% of the side)
  const rr = 0.45;
  const straight = 2 * (1 - rr);
  const arc = (Math.PI / 2) * rr;
  const per = 4 * (straight + arc);
  for (let i = 0; i < Math.round(1000 * scale); i++) {
    let d = rand() * per;
    let x = 0;
    let y = 0;
    for (let side = 0; side < 4; side++) {
      const ang = (side * Math.PI) / 2;
      const ca = Math.cos(ang);
      const sa = Math.sin(ang);
      if (d < straight) {
        const along = -1 + rr + d;
        x = ca - sa * along;
        y = sa + ca * along;
        break;
      }
      d -= straight;
      if (d < arc) {
        const b = ang + d / rr;
        x = ca * (1 - rr) - sa * (1 - rr) + Math.cos(b) * rr;
        y = sa * (1 - rr) + ca * (1 - rr) + Math.sin(b) * rr;
        break;
      }
      d -= arc;
    }
    const j = (rand() - 0.5) * 0.018;
    add(x + j, y + j, 0.14 + rand() * 0.1);
  }
  return { icon: new Float32Array(icon), goal: new Float32Array(goal), count: n };
}

export default function Intro() {
  const [on, setOn] = useState(() => document.documentElement.dataset.intro === "1");
  const canvas = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const root = document.documentElement;
    const words = () => {
      if (root.dataset.opening) root.dataset.opening = "in";
      window.setTimeout(() => delete root.dataset.opening, 1800);
    };
    if (!on) {
      delete root.dataset.intro;
      words();
      return;
    }
    try {
      sessionStorage.setItem(KEY, "1");
    } catch {
      /* private mode: it may play again, that's all */
    }

    const cv = canvas.current;
    const heroEl = document.querySelector<HTMLElement>(".ctn-hero");
    const gl = cv?.getContext("webgl2", { alpha: true, premultipliedAlpha: true, antialias: false, powerPreference: "high-performance" });
    const quit = () => {
      delete root.dataset.intro;
      words();
      setOn(false);
    };
    if (!cv || !gl || !heroEl) {
      quit();
      return;
    }

    const shader = (type: number, src: string) => {
      const s = gl.createShader(type)!;
      gl.shaderSource(s, src);
      gl.compileShader(s);
      return s;
    };
    const program = (vs: string, fs: string) => {
      const p = gl.createProgram()!;
      gl.attachShader(p, shader(gl.VERTEX_SHADER, vs));
      gl.attachShader(p, shader(gl.FRAGMENT_SHADER, fs));
      gl.linkProgram(p);
      return gl.getProgramParameter(p, gl.LINK_STATUS) ? p : null;
    };
    const dots = program(POINTS_VS, POINTS_FS);
    const blur = program(SCREEN_VS, BLUR_FS);
    const compose = program(SCREEN_VS, COMPOSE_FS);
    if (!dots || !blur || !compose) {
      quit();
      return;
    }
    const U = (p: WebGLProgram, n: string) => gl.getUniformLocation(p, n);

    /* the hero's chain, as it hangs now */
    const C = new Float32Array(NL * 3);
    const M = new Float32Array(NL * 9);
    let W = 0;
    let H = 0;
    let hero = { x: 0, y: 0, w: 1, h: 1 };
    let L = arcFor(1.6);
    let count = 0;
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const vao = gl.createVertexArray();
    const bufIcon = gl.createBuffer();
    const bufGoal = gl.createBuffer();
    const glow = [0, 1].map(() => ({ tex: gl.createTexture()!, fb: gl.createFramebuffer()! }));
    let gw = 1;
    let gh = 1;

    const size = () => {
      W = window.innerWidth;
      H = window.innerHeight;
      cv.width = Math.round(W * dpr);
      cv.height = Math.round(H * dpr);
      const b = heroEl.getBoundingClientRect();
      hero = { x: b.left, y: b.top, w: b.width || W, h: b.height || H };
      L = arcFor(hero.w / hero.h);
      // the links whose middles are in the hero's frame
      pose(L, rollAt(T0), 0, 0, C, M);
      const wide = hero.w / hero.h;
      const links: number[] = [];
      for (let i = 0; i < NL; i++) if (Math.abs(C[i * 3]) < wide + 0.2 && Math.abs(C[i * 3 + 1]) < 1.25) links.push(i);
      const p = points(Math.min(W, H) < 700 ? 0.6 : 1, links);
      count = p.count;
      gl.bindVertexArray(vao);
      gl.bindBuffer(gl.ARRAY_BUFFER, bufIcon);
      gl.bufferData(gl.ARRAY_BUFFER, p.icon, gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0);
      gl.vertexAttribPointer(0, 4, gl.FLOAT, false, 0, 0);
      gl.bindBuffer(gl.ARRAY_BUFFER, bufGoal);
      gl.bufferData(gl.ARRAY_BUFFER, p.goal, gl.STATIC_DRAW);
      gl.enableVertexAttribArray(1);
      gl.vertexAttribPointer(1, 4, gl.FLOAT, false, 0, 0);
      gl.bindVertexArray(null);
      // the glow is drawn at half size, then blurred
      gw = Math.max(1, Math.round(cv.width / 2));
      gh = Math.max(1, Math.round(cv.height / 2));
      for (const g of glow) {
        gl.bindTexture(gl.TEXTURE_2D, g.tex);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gw, gh, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        gl.bindFramebuffer(gl.FRAMEBUFFER, g.fb);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, g.tex, 0);
      }
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    };
    size();
    window.addEventListener("resize", size);

    const t0 = performance.now();
    let skipAt: number | null = null;
    let raf = 0;
    let uncovered = false;
    let wordsIn = false;
    const overflow = root.style.overflow;
    root.style.overflow = "hidden";
    const skip = () => {
      if (skipAt === null) skipAt = performance.now();
    };
    const events = ["pointerdown", "wheel", "keydown", "touchstart"] as const;
    events.forEach((e) => window.addEventListener(e, skip, { passive: true }));

    const finish = () => {
      cancelAnimationFrame(raf);
      events.forEach((e) => window.removeEventListener(e, skip));
      window.removeEventListener("resize", size);
      root.style.overflow = overflow;
      quit();
    };

    const drawDots = (t: number, fade: number, scaleDpr: number, sizeMul: number, glareU: number, glareI: number) => {
      gl.useProgram(dots);
      gl.uniform2f(U(dots, "uView"), W, H);
      gl.uniform4f(U(dots, "uHero"), hero.x, hero.y, hero.w, hero.h);
      gl.uniform1f(U(dots, "uDpr"), scaleDpr);
      gl.uniform1f(U(dots, "uSize"), sizeMul);
      gl.uniform1f(U(dots, "uT"), t);
      gl.uniform1f(U(dots, "uIcon"), Math.max(112, Math.min(184, Math.min(W, H) * 0.21)));
      gl.uniform1f(U(dots, "uFade"), fade);
      gl.uniform1f(U(dots, "uGlareU"), glareU);
      gl.uniform1f(U(dots, "uGlareI"), glareI);
      gl.uniform1f(U(dots, "uS"), L.s);
      gl.uniform3fv(U(dots, "uC[0]"), C);
      gl.uniformMatrix3fv(U(dots, "uM[0]"), false, M);
      gl.uniform3f(U(dots, "uArc"), L.cx, L.cy, L.R);
      gl.uniform2f(U(dots, "uSpan"), L.a0, L.a1);
      gl.bindVertexArray(vao);
      gl.drawArrays(gl.POINTS, 0, count);
      gl.bindVertexArray(null);
    };
    const pass = (p: WebGLProgram, from: WebGLTexture, to: WebGLFramebuffer | null) => {
      gl.bindFramebuffer(gl.FRAMEBUFFER, to);
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, from);
      gl.uniform1i(U(p, "uTex"), 0);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    };

    const frame = (now: number) => {
      const t = (now - t0) / 1000;
      const cut = skipAt === null ? 1 : 1 - clamp((now - skipAt) / 1000 / SKIP);
      if (t >= END || cut <= 0) return finish();
      if (!wordsIn && (t >= WORDS || skipAt !== null)) {
        wordsIn = true;
        root.dataset.opening = "in";
      }
      pose(L, rollAt(T0 + t), 0, 0, C, M);
      const ground = (1 - smooth(span(t, GROUND_OUT))) * cut;
      const fade = (1 - smooth(span(t, DOTS_OUT))) * cut;
      const glareU = -0.15 + 1.3 * clamp(span(t, GLARE));
      const glareI = Math.sin(Math.PI * clamp(span(t, GLARE)));

      // the glow: the dots at half size, a little larger, blurred twice
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE, gl.ONE);
      gl.bindFramebuffer(gl.FRAMEBUFFER, glow[0].fb);
      gl.viewport(0, 0, gw, gh);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT);
      drawDots(t, fade, dpr * 0.5, 1.8, glareU, glareI);
      gl.disable(gl.BLEND);
      gl.useProgram(blur);
      for (const k of [1.0, 2.2]) {
        gl.uniform2f(U(blur, "uStep"), k / gw, 0);
        pass(blur, glow[0].tex, glow[1].fb);
        gl.uniform2f(U(blur, "uStep"), 0, k / gh);
        pass(blur, glow[1].tex, glow[0].fb);
      }
      // the window: the black and the glow, then the sharp dots over them
      gl.viewport(0, 0, cv.width, cv.height);
      gl.useProgram(compose);
      gl.uniform1f(U(compose, "uGround"), ground);
      gl.uniform1f(U(compose, "uGain"), 1.15);
      pass(compose, glow[0].tex, null);
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE, gl.ONE);
      drawDots(t, fade, dpr, 1, glareU, glareI);

      // the canvas covers the page now: the pre-paint cover can go
      if (!uncovered) {
        uncovered = true;
        delete root.dataset.intro;
      }
      raf = requestAnimationFrame(frame);
    };
    raf = requestAnimationFrame(frame);

    return () => {
      cancelAnimationFrame(raf);
      events.forEach((e) => window.removeEventListener(e, skip));
      window.removeEventListener("resize", size);
      root.style.overflow = overflow;
      delete root.dataset.intro;
    };
  }, [on]);

  if (!on) return null;
  return <canvas ref={canvas} className="intro" aria-hidden="true" />;
}
