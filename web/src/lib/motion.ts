/* The app's motion helpers, for the web: a CSS cubic-bezier as a function of time, and a tween that
   reads its value at any moment (the same idea as Design/Tween.swift and UnitCurve.css in the app). */

export type Curve = (t: number) => number;

/** cubic-bezier(x1, y1, x2, y2) as a function of progress 0…1 (y may overshoot, as in a spring). */
export function bezier(x1: number, y1: number, x2: number, y2: number): Curve {
  const ax = 3 * x1 - 3 * x2 + 1;
  const bx = 3 * x2 - 6 * x1;
  const cx = 3 * x1;
  const ay = 3 * y1 - 3 * y2 + 1;
  const by = 3 * y2 - 6 * y1;
  const cy = 3 * y1;
  const xAt = (s: number) => ((ax * s + bx) * s + cx) * s;
  const dxAt = (s: number) => (3 * ax * s + 2 * bx) * s + cx;
  return (t: number) => {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    let s = t;
    for (let i = 0; i < 6; i++) {
      const dx = dxAt(s);
      if (Math.abs(dx) < 1e-6) break;
      s -= (xAt(s) - t) / dx;
    }
    s = Math.min(1, Math.max(0, s));
    return ((ay * s + by) * s + cy) * s;
  };
}

export const linear: Curve = (t) => Math.min(1, Math.max(0, t));

/** A number that moves from one value to another over a set time, read at any moment (ms clock). */
export class Tween {
  private from: number;
  private to: number;
  private start = 0;
  private dur = 0;
  private curve: Curve = linear;

  constructor(v: number) {
    this.from = v;
    this.to = v;
  }

  set(v: number) {
    this.from = v;
    this.to = v;
    this.dur = 0;
  }

  go(v: number, now: number, seconds: number, delay: number, curve: Curve) {
    this.from = this.value(now);
    this.to = v;
    this.start = now + delay * 1000;
    this.dur = seconds * 1000;
    this.curve = curve;
  }

  value(now: number) {
    if (this.dur <= 0 || now >= this.start + this.dur) return this.to;
    if (now <= this.start) return this.from;
    return this.from + (this.to - this.from) * this.curve((now - this.start) / this.dur);
  }
}

/** Watches prefers-reduced-motion. */
export function prefersReduced() {
  return typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}
