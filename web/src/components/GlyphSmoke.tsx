// Construct Design · glyph smoke, ported from the app (client/Sources/VeyaMoney/Design/GlyphSmoke.swift).
// Its motion is tuned by hand: leave the physics.

/**
 * Smoke, set in type: the background of the app's splash screen. A slow plume turns over itself across a
 * grid of monospace characters, thin air as dots and commas, thick smoke as # and @. The pointer is a match:
 * the characters under it catch and the heat rises off its path, cooling back to grey as it climbs. The type
 * is re-set 15 times a second, so it reads as type and not video. It fills its positioned parent and sits
 * behind what is on top; the pointer still reaches the content. Paused off screen. Reduced motion: one still
 * frame; the characters under the pointer still light up, nothing rises.
 */

import { useEffect, useRef } from "react";

type Props = {
  /** the colour of the type the pointer lights */
  tone?: string;
  /** the colour of the smoke's type */
  ink?: string;
  /** the type size in px */
  size?: number;
  speed?: number;
  glyphs?: string;
  className?: string;
};

const LEVELS = 5; // shades of ink, and of heat

class SmokeField {
  cols = 0;
  rows = 0;
  cw = 8;
  ch = 15;
  heat = new Float32Array(0);
  next = new Float32Array(0);
  clock = 30; // seconds of smoke; only advances while running
  last = 0;
  running = false;
  pc = -1;
  pr = -1;
  inside = false;

  private hash(x: number, y: number) {
    const s = Math.sin(x * 127.1 + y * 311.7) * 43758.5453;
    return s - Math.floor(s);
  }

  noise(x: number, y: number) {
    const xi = Math.floor(x);
    const yi = Math.floor(y);
    let fx = x - xi;
    let fy = y - yi;
    fx = fx * fx * (3 - 2 * fx);
    fy = fy * fy * (3 - 2 * fy);
    const a = this.hash(xi, yi);
    const b = this.hash(xi + 1, yi);
    const c = this.hash(xi, yi + 1);
    const d = this.hash(xi + 1, yi + 1);
    return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy;
  }

  /** how thick the smoke is at a cell: noise pulled through itself, climbing */
  smoke(c: number, r: number, t: number) {
    const x = (c * this.cw) / 150;
    const y = (r * this.ch) / 150;
    const wx = this.noise(x * 1.3 + 3.1, y * 1.3 + t * 0.35) - 0.5;
    const wy = this.noise(x * 1.3 - 7.7, y * 1.3 + t * 0.3 + 9.2) - 0.5;
    const n = 0.68 * this.noise(x * 1.9 + wx * 2.6 + t * 0.07, y * 1.9 + wy * 2.6 + t * 0.5) + 0.32 * this.noise(x * 4.3 - wx * 2, y * 4.3 + t * 0.85);
    const k = (n - 0.4) / 0.4;
    return k < 0 ? 0 : k > 1 ? 1 : k * k * (3 - 2 * k);
  }

  fit(w: number, h: number, type: number) {
    this.cw = type * 0.64;
    this.ch = type * 1.18;
    const c = Math.ceil(w / this.cw) + 1;
    const r = Math.ceil(h / this.ch) + 1;
    if (c === this.cols && r === this.rows) return;
    this.cols = c;
    this.rows = r;
    this.heat = new Float32Array(c * r);
    this.next = new Float32Array(c * r);
  }

  /** the match: heat goes in under the pointer… */
  strike(amount: number) {
    if (!this.inside || this.cols === 0) return;
    for (let dr = -2; dr <= 2; dr++) {
      for (let dc = -3; dc <= 3; dc++) {
        const c = this.pc + dc;
        const r = this.pr + dr;
        if (c < 0 || r < 0 || c >= this.cols || r >= this.rows) continue;
        const d = Math.hypot(dc * 0.62, dr);
        const k = Math.max(0, 1 - d / 2.4);
        const i = r * this.cols + c;
        this.heat[i] = Math.min(1.25, this.heat[i] + k * amount);
      }
    }
  }

  /** …and rises: every cell takes most of the heat of the cell below it (nudged by the air), and loses a little */
  rise(t: number) {
    const { cols, rows, heat, next } = this;
    for (let r = 0; r < rows; r++) {
      for (let c = 0; c < cols; c++) {
        const lean = this.noise(c * 0.21 + t * 0.6, r * 0.21 - t * 0.4) > 0.5 ? 1 : -1;
        const below = r + 1 < rows ? heat[(r + 1) * cols + Math.min(cols - 1, Math.max(0, c + lean))] : 0;
        const side = heat[r * cols + Math.min(cols - 1, Math.max(0, c - lean))];
        next[r * cols + c] = (heat[r * cols + c] * 0.36 + below * 0.54 + side * 0.08) * 0.985;
      }
    }
    this.heat = next;
    this.next = heat;
  }

  frame(now: number, w: number, h: number, type: number, speed: number, still: boolean) {
    this.fit(w, h, type);
    this.running = !still;
    if (still) {
      this.heat.fill(0);
      this.strike(1);
      return;
    }
    const dt = Math.min(0.12, this.last ? (now - this.last) / 1000 : 1 / 15);
    this.last = now;
    if (dt <= 0) return;
    this.clock += dt * speed;
    this.strike(0.55);
    this.rise(this.clock);
  }

  aim(x: number, y: number) {
    this.pc = Math.floor(x / this.cw);
    this.pr = Math.floor(y / this.ch);
    this.inside = true;
    if (this.running) this.strike(0.3); // a fast stroke still leaves an unbroken trail
  }
}

export default function GlyphSmoke({ tone = "#ffffff", ink = "rgba(255,255,255,.32)", size = 13, speed = 1, glyphs = " .,:;~+=*xX#%@", className }: Props) {
  const canvas = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const el = canvas.current;
    const g = el?.getContext("2d");
    if (!el || !g) return;
    const field = new SmokeField();
    const set = Array.from(glyphs.length > 1 ? glyphs : " .:+#@");
    const top = set.length - 1;
    const type = Math.max(7, Math.min(40, size));
    const mq = window.matchMedia("(prefers-reduced-motion: reduce)");
    let still = mq.matches;
    let visible = true;
    let w = 0;
    let h = 0;
    let raf = 0;
    let lastDraw = 0;

    const resize = () => {
      const r = el.getBoundingClientRect();
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      w = r.width;
      h = r.height;
      el.width = Math.round(w * dpr);
      el.height = Math.round(h * dpr);
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
    };

    const draw = () => {
      g.clearRect(0, 0, w, h);
      g.font = `500 ${type}px ui-monospace, "SF Mono", SFMono-Regular, Menlo, Consolas, monospace`;
      g.textAlign = "center";
      g.textBaseline = "middle";
      // sort the cells into a few shades first, so each shade is set once
      const cool: number[][] = Array.from({ length: LEVELS }, () => []);
      const hot: number[][] = Array.from({ length: LEVELS }, () => []);
      const { cols, rows, heat, cw, ch } = field;
      for (let r = 0; r < rows; r++) {
        for (let c = 0; c < cols; c++) {
          const s = field.smoke(c, r, field.clock);
          const q = Math.min(1, heat[r * cols + c]);
          const v = Math.min(1, s + q * 0.9);
          const k = Math.round(v * top);
          if (k <= 0) continue;
          const shade = Math.min(LEVELS - 1, Math.floor((q > 0.12 ? q : v) * LEVELS));
          (q > 0.12 ? hot : cool)[shade].push(c, r, k);
        }
      }
      for (let pass = 0; pass < 2; pass++) {
        const buckets = pass === 1 ? hot : cool;
        g.fillStyle = pass === 1 ? tone : ink;
        for (let l = 0; l < LEVELS; l++) {
          const b = buckets[l];
          if (!b.length) continue;
          g.globalAlpha = pass === 1 ? 0.45 + (0.55 * (l + 1)) / LEVELS : 0.22 + (0.68 * (l + 1)) / LEVELS;
          for (let i = 0; i < b.length; i += 3) g.fillText(set[b[i + 2]], (b[i] + 0.5) * cw, (b[i + 1] + 0.5) * ch);
        }
      }
      g.globalAlpha = 1;
    };

    const tick = (now: number) => {
      raf = requestAnimationFrame(tick);
      if (now - lastDraw < 1000 / 15 - 2) return; // the type is re-set 15 times a second
      lastDraw = now;
      field.frame(now, w, h, type, speed, false);
      draw();
    };
    const run = () => {
      cancelAnimationFrame(raf);
      raf = 0;
      field.last = 0;
      if (still) {
        field.frame(0, w, h, type, speed, true);
        draw();
      } else if (visible) raf = requestAnimationFrame(tick);
    };

    const move = (e: PointerEvent) => {
      const r = el.getBoundingClientRect();
      const x = e.clientX - r.left;
      const y = e.clientY - r.top;
      if (x < 0 || y < 0 || x > r.width || y > r.height) {
        field.inside = false;
        return;
      }
      field.aim(x, y);
      if (still) {
        field.frame(0, w, h, type, speed, true);
        draw();
      }
    };
    const leave = () => {
      field.inside = false;
      if (still) {
        field.frame(0, w, h, type, speed, true);
        draw();
      }
    };

    resize();
    run();
    const ro = new ResizeObserver(() => {
      resize();
      if (still || !visible) {
        field.frame(0, w, h, type, speed, still);
        draw();
      }
    });
    ro.observe(el);
    const io = new IntersectionObserver(([e]) => {
      visible = e.isIntersecting;
      run();
    });
    io.observe(el);
    const sync = () => {
      still = mq.matches;
      run();
    };
    mq.addEventListener("change", sync);
    window.addEventListener("pointermove", move, { passive: true });
    window.addEventListener("pointerdown", move, { passive: true });
    document.addEventListener("pointerleave", leave);
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
      io.disconnect();
      mq.removeEventListener("change", sync);
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerdown", move);
      document.removeEventListener("pointerleave", leave);
    };
  }, [tone, ink, size, speed, glyphs]);

  return <canvas ref={canvas} className={className} aria-hidden style={{ position: "absolute", inset: 0, width: "100%", height: "100%", display: "block", pointerEvents: "none" }} />;
}
