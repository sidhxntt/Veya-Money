// Wren's drop, ported from the app (client/Sources/VeyaMoney/Views/AI/WrenKit.swift, `WrenDrop`). The motion is the
// app's, tuned by hand: leave the physics. Here it plays the app's own loop on its own (listens, works, writes,
// settles), small, so the two stage rings are off as on the app's Profile tile.
import { useEffect, useRef } from "react";

export type Phase = "idle" | "listening" | "working" | "speaking" | "done";

/** The loop it plays: each state for this long (seconds). */
export const SCRIPT: [Phase, number][] = [
  ["idle", 1.6],
  ["listening", 3.4],
  ["working", 2.8],
  ["speaking", 2.6],
  ["done", 1.9],
];

/** The app's geometry, in its own points: the drop sits in a 312-tall stage. */
const HEIGHT = 312, R = 84, CY = 152, N = 360, S = 26;
/** How much of that stage shows: the drop's reach (the waveform ring is 1.52 R), with a little air. */
const VIEW = 276;
/** With the stage (its two quiet rings, 1.9 R the outer) the view takes them in. */
const VIEW_STAGE = 344;
/** The one live colour (the app's blue). */
const ACC = "47,107,255";

const TARGET: Record<Phase, number> = { idle: 0.84, listening: 0.98, working: 0.88, speaking: 0.94, done: 0.8 };

/** A smooth, repeatable wobble in −1…1. */
const wob = (x: number) => Math.sin(x * 1.7 + 1.3) * 0.5 + Math.sin(x * 3.1 + 4.1) * 0.3 + Math.sin(x * 5.3 + 0.7) * 0.2;

class Drop {
  phase: Phase = "idle";
  reduced = false;
  /** The two quiet rings round it, as on the app's Wren screen; off where it's shown small. */
  stage = false;
  energy = 0;
  pulse = 0;
  private listen = 0; private think = 0; private speak = 0; private done = 0;
  private scale = 0.84; private vel = 0; private tick = 0; private time = 0; private speech = 0; private env = 0;
  private prev: number | null = null;
  private xs = new Float64Array(N);
  private ys = new Float64Array(N);

  step(now: number) {
    const dt = this.prev === null ? 0 : Math.min(0.05, Math.max(0, now - this.prev));
    this.prev = now;
    if (!this.reduced) this.time += dt;
    const ease = this.reduced ? 1 : 1 - Math.exp(-dt * 7);
    const p = this.phase;
    this.listen += ((p === "listening" ? 1 : 0) - this.listen) * ease;
    this.think += ((p === "working" ? 1 : 0) - this.think) * ease;
    this.speak += ((p === "speaking" ? 1 : 0) - this.speak) * ease;
    this.done += ((p === "done" ? 1 : 0) - this.done) * ease;
    const target = TARGET[p];
    if (this.reduced) { this.scale = target; this.vel = 0; }
    else { this.vel += ((target - this.scale) * 190 - this.vel * 13) * dt; this.scale += this.vel * dt; }
    this.tick += ((this.done > 0.6 ? 1 : 0) - this.tick) * (this.reduced ? 1 : 1 - Math.exp(-dt * 9));
    this.energy *= Math.exp(-dt * 3.2);
    this.pulse *= Math.exp(-dt * 9);
    // each word adds to one smooth swell that breathes while the answer types out
    this.speech += (this.pulse - this.speech) * (1 - Math.exp(-dt * 6));
    // a voice: syllables and breaths
    const t = this.time;
    const syll = Math.max(0, Math.sin(t * 9.1) * 0.5 + Math.sin(t * 14.3 + 1) * 0.3 + Math.sin(t * 3.3 + 2) * 0.35 + 0.35);
    this.env = this.reduced ? 0.7 : Math.min(1, syll * 0.8 + this.energy * 0.75);
  }

  /** `k` maps the app's points to canvas pixels; `hair` is one CSS pixel in the app's points. */
  draw(c: CanvasRenderingContext2D, width: number, hair: number) {
    const { listen, think, speak, done, time, env, xs, ys } = this;
    const CX = width / 2;
    const r0 = R * this.scale;
    const acc = (o: number) => `rgba(${ACC},${o})`;
    const circle = (x: number, y: number, r: number) => { c.beginPath(); c.arc(x, y, r, 0, Math.PI * 2); };

    // the stage: two quiet rings
    if (this.stage) {
      c.strokeStyle = "rgba(255,255,255,.07)"; c.lineWidth = hair;
      for (const rr of [R * 1.52, R * 1.9]) { circle(CX, CY, rr); c.stroke(); }
    }
    // while listening the inner ring is the waveform
    if (listen > 0.02) {
      c.beginPath();
      for (let i = 0; i <= 180; i++) {
        const a = (i / 180) * 2 * Math.PI;
        const v = wob(Math.cos(a) * 3.1 + Math.sin(a * 2) * 2.3 + time * 6) * Math.sin(a * 24 + time * 9);
        const rr = R * 1.52 + v * env * 13 * listen;
        const x = CX + Math.cos(a) * rr, y = CY + Math.sin(a) * rr;
        if (i === 0) c.moveTo(x, y); else c.lineTo(x, y);
      }
      c.strokeStyle = acc(0.9 * listen);
      c.lineWidth = Math.max(1.6, hair * 1.2);
      c.stroke();
    }

    // on black the floor glows a little where it sits, instead of a shadow
    c.save();
    c.translate(0, CY + R * 1.24);
    c.scale(1, 0.13);
    const fg = c.createRadialGradient(CX, 0, 0, CX, 0, r0 * 1.25);
    fg.addColorStop(0, "rgba(255,255,255,.09)"); fg.addColorStop(1, "rgba(255,255,255,0)");
    c.fillStyle = fg; circle(CX, 0, r0 * 1.25); c.fill();
    c.restore();

    // the body: one closed curve, every state adds its own term
    const loose = 1 - done;
    const rot = time * 0.22;
    const orbit = [0, 1, 2].map((j) => {
      const o = time * 1.55 + (j * 2 * Math.PI) / 3 + Math.sin(time * 0.9 + j) * 0.35;
      const w = o % (2 * Math.PI);
      return w < 0 ? w + 2 * Math.PI : w;
    });
    for (let i = 0; i < N; i++) {
      const a = (i / N) * 2 * Math.PI;
      let r = r0;
      r += loose * (2.4 * Math.sin(2 * a + time * 0.7) + 1.7 * Math.sin(3 * a - time * 0.5));
      if (listen > 0.01) {
        const amp = 0.5 + 0.5 * wob(Math.cos(a) * 2.2 + Math.sin(a * 2) * 1.7 + time * 3.4);
        const spike = Math.pow(0.5 + 0.5 * Math.cos(S * (a + rot)), 2.6);
        r += listen * loose * (r0 * 0.5 * env * (0.25 + 0.75 * amp) * spike - r0 * 0.1 * env);
      }
      if (think > 0.01) {
        let bulge = 0;
        for (const o of orbit) {
          let d = Math.abs(a - o);
          if (d > Math.PI) d = 2 * Math.PI - d;
          bulge += Math.exp(-(d * d) / 0.05);
        }
        r += think * loose * (7 * Math.sin(3 * a - time * 2.6) + 4 * Math.sin(5 * a + time * 1.9) + 2.5 * Math.sin(2 * a - time * 3.3) + bulge * 9);
      }
      if (speak > 0.01) {
        r += speak * loose * (this.speech * 11 + this.speech * 4 * Math.sin(2 * a + time * 2) + 3 * Math.sin(3 * a - time * 1.6));
      }
      xs[i] = CX + Math.cos(a) * r;
      ys[i] = CY + Math.sin(a) * r;
    }
    const shape = new Path2D();
    shape.moveTo(xs[0], ys[0]);
    for (let i = 1; i < N; i++) shape.lineTo(xs[i], ys[i]);
    shape.closePath();

    // black glass, lit from the upper left
    const gloss = (x: number, y: number, rad: number) => {
      const gx = x - rad * 0.36, gy = y - rad * 0.46;
      const g = c.createRadialGradient(gx, gy, 0, gx, gy, rad * 1.75);
      g.addColorStop(0, "#6A7083"); g.addColorStop(0.2, "#2A2D37"); g.addColorStop(0.55, "#111217"); g.addColorStop(1, "#000");
      return g;
    };
    const ellipse = (x: number, y: number, rx: number, ry: number, angle: number, fill: string) => {
      c.beginPath(); c.ellipse(x, y, rx, ry, angle, 0, Math.PI * 2); c.fillStyle = fill; c.fill();
    };

    // the three droplets that pinch off while it thinks (they sink back in when it stops)
    if (think > 0.03) {
      orbit.forEach((o, j) => {
        const rho = r0 * 0.5 + think * (r0 * 0.92 + 5 * Math.sin(time * 2.1 + j * 2));
        const rad = (6.5 + j * 2.2) * Math.min(1, think * 1.4);
        const x = CX + Math.cos(o) * rho, y = CY + Math.sin(o) * rho;
        c.fillStyle = gloss(x, y, rad); circle(x, y, rad); c.fill();
        ellipse(x - rad * 0.3, y - rad * 0.38, rad * 0.3, rad * 0.17, -0.6, "rgba(255,255,255,.7)");
      });
    }
    c.fillStyle = gloss(CX, CY, r0);
    c.fill(shape);

    c.save();
    c.clip(shape);
    // ridges running up each spike
    if (listen > 0.03) {
      c.lineWidth = 2.2; c.lineCap = "round";
      for (let j = 0; j < S; j++) {
        const a = (j / S) * 2 * Math.PI - rot;
        const amp = 0.5 + 0.5 * wob(Math.cos(a) * 2.2 + Math.sin(a * 2) * 1.7 + time * 3.4);
        const lit = 0.5 + 0.5 * Math.cos(a + 2.3); // the light comes from the upper left
        const alpha = (0.1 + 0.5 * lit) * env * amp * listen;
        if (alpha < 0.004) continue;
        const fx = CX + Math.cos(a) * r0 * 0.55, fy = CY + Math.sin(a) * r0 * 0.55;
        const g = c.createLinearGradient(fx, fy, CX + Math.cos(a) * r0 * 1.35, CY + Math.sin(a) * r0 * 1.35);
        g.addColorStop(0, "rgba(255,255,255,0)"); g.addColorStop(1, `rgba(255,255,255,${alpha})`);
        c.strokeStyle = g;
        c.beginPath(); c.moveTo(fx, fy); c.lineTo(CX + Math.cos(a) * r0 * 1.5, CY + Math.sin(a) * r0 * 1.5); c.stroke();
      }
    }
    // bounce light in the accent, from the lower right
    const live = Math.max(listen, think * 0.75, speak * 0.6);
    const bx = CX + r0 * 0.62, by = CY + r0 * 0.72;
    c.globalCompositeOperation = "lighter";
    const bg = c.createRadialGradient(bx, by, 0, bx, by, r0 * 1.05);
    bg.addColorStop(0, acc(0.3 + 0.5 * live)); bg.addColorStop(1, acc(0));
    c.fillStyle = bg; c.fillRect(0, 0, width, HEIGHT);
    // the window in it: a soft highlight and a hard glint that drift with the surface
    const hx = CX - r0 * 0.36 + Math.sin(time * 0.8) * 3, hy = CY - r0 * 0.44 + Math.cos(time * 0.6) * 2;
    c.save();
    c.translate(hx, hy); c.rotate(-0.62); c.scale(1, 0.56);
    const sg = c.createRadialGradient(0, 0, 0, 0, 0, r0 * 0.52);
    sg.addColorStop(0, "rgba(255,255,255,.62)"); sg.addColorStop(0.45, "rgba(255,255,255,.16)"); sg.addColorStop(1, "rgba(255,255,255,0)");
    c.fillStyle = sg; c.fillRect(-r0, -r0, r0 * 2, r0 * 2);
    c.restore();
    c.globalCompositeOperation = "source-over";
    ellipse(hx - r0 * 0.06, hy - r0 * 0.05, r0 * 0.12, r0 * 0.052, -0.62, "rgba(255,255,255,.92)");
    c.restore();

    // a thin rim so the edge reads as liquid, and against the black
    c.strokeStyle = "rgba(255,255,255,.14)"; c.lineWidth = hair; c.stroke(shape);

    // done: the tick draws itself
    if (this.tick > 0.01) {
      const pts = [[-0.34, 0.03], [-0.09, 0.27], [0.37, -0.25]];
      const l1 = Math.hypot(0.25, 0.24), l2 = Math.hypot(0.46, 0.52), p = this.tick * (l1 + l2);
      const at = (x: number, y: number): [number, number] => [CX + x * r0, CY + y * r0];
      c.beginPath();
      c.moveTo(...at(pts[0][0], pts[0][1]));
      const a1 = Math.min(1, p / l1);
      c.lineTo(...at(pts[0][0] + (pts[1][0] - pts[0][0]) * a1, pts[0][1] + (pts[1][1] - pts[0][1]) * a1));
      if (p > l1) {
        const a2 = Math.min(1, (p - l1) / l2);
        c.lineTo(...at(pts[1][0] + (pts[2][0] - pts[1][0]) * a2, pts[1][1] + (pts[2][1] - pts[1][1]) * a2));
      }
      c.strokeStyle = "#fff"; c.lineWidth = 7.5; c.lineCap = "round"; c.lineJoin = "round"; c.stroke();
    }
  }
}

export default function WrenDrop({ className, stage = false, onPhase }: { className?: string; stage?: boolean; onPhase?: (phase: Phase, loop: number) => void }) {
  const ref = useRef<HTMLCanvasElement>(null);
  const tell = useRef(onPhase);
  tell.current = onPhase;

  useEffect(() => {
    const cv = ref.current;
    const c = cv?.getContext("2d");
    if (!cv || !c) return;
    const drop = new Drop();
    drop.stage = stage;
    const view = stage ? VIEW_STAGE : VIEW;
    let loop = 0;
    const mq = window.matchMedia("(prefers-reduced-motion: reduce)");
    let raf = 0, seen = true, w = 0, h = 0, dpr = 1;
    let beat = 0, at = 0, nextWord = 0;
    let started: number | null = null;

    const size = () => {
      const r = cv.getBoundingClientRect();
      dpr = Math.min(2, window.devicePixelRatio || 1);
      w = r.width; h = r.height;
      cv.width = Math.max(1, Math.round(w * dpr)); cv.height = Math.max(1, Math.round(h * dpr));
    };
    const paint = () => {
      if (!w || !h) return;
      // app points → CSS pixels: the drop's own reach (spikes, waveform ring, droplets) fills the height, centred
      const k = h / view;
      c.setTransform(1, 0, 0, 1, 0, 0);
      c.clearRect(0, 0, cv.width, cv.height);
      c.setTransform(k * dpr, 0, 0, k * dpr, 0, (h / 2 - CY * k) * dpr);
      drop.draw(c, w / k, 1 / k);
    };
    const frame = (ms: number) => {
      raf = 0;
      const now = ms / 1000;
      if (started === null) { started = now; at = now; }
      // the app's loop, played on its own
      if (now - at > SCRIPT[beat][1]) {
        at = now;
        beat = (beat + 1) % SCRIPT.length;
        if (beat === 0) loop++;
        drop.phase = SCRIPT[beat][0];
        tell.current?.(drop.phase, loop);
        if (drop.phase === "listening") drop.energy = 0.6;
        if (drop.phase === "speaking") nextWord = now;
      }
      // a word every 74 ms while it writes, as the app does
      if (drop.phase === "speaking" && now >= nextWord) { drop.pulse = 1; nextWord = now + 0.074; }
      drop.step(now);
      paint();
      if (seen && !document.hidden && !drop.reduced) raf = requestAnimationFrame(frame);
    };
    const start = () => { if (!raf && seen && !document.hidden && !drop.reduced) raf = requestAnimationFrame(frame); };
    const stop = () => { if (raf) cancelAnimationFrame(raf); raf = 0; drop.step(performance.now() / 1000); };
    const still = () => {
      // reduced motion: the drop at rest, no loop
      drop.reduced = mq.matches;
      if (drop.reduced) { stop(); drop.phase = "idle"; drop.step(performance.now() / 1000); paint(); tell.current?.("done", 0); }
      else start();
    };

    size();
    still();
    paint();
    const ro = new ResizeObserver(() => { size(); paint(); });
    ro.observe(cv);
    const io = new IntersectionObserver(([e]) => { seen = e.isIntersecting; if (seen) start(); else stop(); });
    io.observe(cv);
    const vis = () => (document.hidden ? stop() : start());
    document.addEventListener("visibilitychange", vis);
    mq.addEventListener("change", still);
    return () => {
      stop();
      ro.disconnect(); io.disconnect();
      document.removeEventListener("visibilitychange", vis);
      mq.removeEventListener("change", still);
    };
  }, [stage]);

  return <canvas ref={ref} className={className} aria-hidden="true" />;
}
