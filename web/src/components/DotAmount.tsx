// Construct Design · dot-amount, ported from the app (client/Sources/VeyaMoney/Design/DotAmount.swift), as on
// its splash screen. Its motion is tuned by hand: leave the timings.

/**
 * An amount set in dots, like the display on a card reader: five dots wide and seven tall per figure. When
 * the amount changes the dots don't blink, they travel: each lit dot slides to the nearest place the new
 * amount needs, the spare ones drop off and missing ones fall in from above, column after column.
 * Reduced motion: the new amount simply appears.
 */

import { useEffect, useRef, useState } from "react";
import { Tween, bezier, linear, prefersReduced } from "../lib/motion";

export type Account = { label: string; text: string };

type Props = {
  accounts: Account[];
  /** which one is showing */
  index: number;
  /** the colour of the lit dots */
  tone?: string;
  /** the largest pitch, in px; the board is otherwise as wide as its container */
  maxPitch?: number;
  /** the dim grid of every place a dot could be */
  grid?: boolean;
  /** the label above the board */
  label?: boolean;
  /** the fewest columns the board takes (the app's board is 41 wide; 0 fits the longest amount) */
  minColumns?: number;
  /** where a shorter amount sits on the board */
  align?: "center" | "left";
  onTap?: () => void;
  className?: string;
};

/* seven rows per glyph, "1" is a lit dot; figures are five dots wide, the comma two, the point one */
const ROWS: Record<string, string[]> = {
  "0": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
  "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
  "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
  "3": ["01110", "10001", "00001", "00110", "00001", "10001", "01110"],
  "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
  "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
  "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
  "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
  "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
  "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
  "₹": ["11111", "00010", "11111", "00010", "11100", "00110", "00011"],
  "+": ["00000", "00100", "00100", "11111", "00100", "00100", "00000"],
  "-": ["00000", "00000", "00000", "01110", "00000", "00000", "00000"],
  ",": ["00", "00", "00", "00", "00", "01", "10"],
  ".": ["0", "0", "0", "0", "0", "0", "1"],
  " ": ["00", "00", "00", "00", "00", "00", "00"],
};
const glyph = (ch: string) => ROWS[ch] ?? ROWS[" "];

function layout(text: string) {
  const pts: { c: number; r: number }[] = [];
  let x = 0;
  for (const ch of text) {
    const g = glyph(ch);
    for (let r = 0; r < 7; r++) for (let c = 0; c < g[r].length; c++) if (g[r][c] === "1") pts.push({ c: x + c, r });
    x += g[0].length + 1;
  }
  return pts;
}
export function columns(text: string) {
  let x = 0;
  for (const ch of text) x += glyph(ch)[0].length + 1;
  return Math.max(0, x - 1);
}

const spring = bezier(0.3, 1.35, 0.5, 1);
const fall = bezier(0.5, 0, 0.9, 0.4);

type Dot = { c: Tween; r: Tween; fade: Tween; scale: Tween; out: boolean; home: { c: number; r: number } };

class Field {
  dots: Dot[] = [];
  reset(text: string, shift: number) {
    this.dots = layout(text).map((p) => ({ c: new Tween(p.c + shift), r: new Tween(p.r), fade: new Tween(1), scale: new Tween(1), out: false, home: { c: p.c + shift, r: p.r } }));
  }
  /** the dots lit now go to the places the new text needs; what's left over drops out, what's missing falls in */
  settle(text: string, shift: number, now: number, still: boolean) {
    const pts = layout(text).map((p) => ({ c: p.c + shift, r: p.r }));
    const free = this.dots.filter((d) => !d.out);
    const used = free.map(() => false);
    const want = pts.map(() => -1);
    pts.forEach((pt, k) => {
      const i = free.findIndex((d, j) => !used[j] && d.home.c === pt.c && d.home.r === pt.r);
      if (i >= 0) {
        used[i] = true;
        want[k] = i;
      }
    });
    const next: Dot[] = [];
    pts.forEach((pt, k) => {
      let i = want[k];
      if (i < 0) {
        let best = Infinity;
        free.forEach((d, j) => {
          if (used[j]) return;
          const far = (d.home.c - pt.c) ** 2 + (d.home.r - pt.r) ** 2;
          if (far < best) {
            best = far;
            i = j;
          }
        });
        if (i >= 0) used[i] = true;
      }
      const delay = (pt.c * 9 + pt.r * 5) / 1000;
      if (i >= 0) {
        const dot = free[i];
        const stay = dot.home.c === pt.c && dot.home.r === pt.r;
        if (still) {
          dot.c.set(pt.c);
          dot.r.set(pt.r);
        } else if (!stay) {
          dot.c.go(pt.c, now, 0.56, delay, spring);
          dot.r.go(pt.r, now, 0.56, delay, spring);
        }
        dot.home = { c: pt.c, r: pt.r };
        next.push(dot);
      } else {
        // a new one falls in from three rows up, small and faint
        const dot: Dot = { c: new Tween(pt.c), r: new Tween(pt.r - 3), fade: new Tween(0), scale: new Tween(0.3), out: false, home: { c: pt.c, r: pt.r } };
        if (still) {
          dot.r.set(pt.r);
          dot.fade.set(1);
          dot.scale.set(1);
        } else {
          dot.r.go(pt.r, now, 0.52, delay, spring);
          dot.fade.go(1, now, 0.52, delay, spring);
          dot.scale.go(1, now, 0.52, delay, spring);
        }
        next.push(dot);
      }
    });
    // what's left over drops off the board
    free.forEach((dot, j) => {
      if (used[j]) return;
      dot.out = true;
      if (still) dot.fade.set(0);
      else {
        const delay = (dot.home.c * 5) / 1000;
        dot.r.go(dot.home.r + 4, now, 0.46, delay, fall);
        dot.fade.go(0, now, 0.36, delay + 0.1, linear);
      }
      next.push(dot);
    });
    this.dots = [...next, ...this.dots.filter((d) => d.out)];
  }
  sweep() {
    this.dots = this.dots.filter((d) => !d.out);
  }
}

export default function DotAmount({ accounts, index, tone = "#F4F4F2", maxPitch = 9, grid = false, label = true, minColumns = 41, align = "center", onTap, className }: Props) {
  const list = accounts.length ? accounts : [{ label: "", text: "0" }];
  const i = ((index % list.length) + list.length) % list.length;
  const now = list[i];
  const board = Math.max(minColumns, Math.max(...list.map((a) => columns(a.text))) + 2);
  const shift = align === "left" ? 0 : Math.floor((board - columns(now.text)) / 2);

  const wrap = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const field = useRef<Field | null>(null);
  const [pitch, setPitch] = useState(maxPitch);
  const raf = useRef(0);

  /* the pitch follows the container's width */
  useEffect(() => {
    const el = wrap.current;
    if (!el) return;
    const fit = () => setPitch(Math.min(maxPitch, el.clientWidth / board));
    fit();
    const ro = new ResizeObserver(fit);
    ro.observe(el);
    return () => ro.disconnect();
  }, [board, maxPitch]);

  /* draw: every frame for 1.2 s after a change, then once */
  useEffect(() => {
    const el = canvas.current;
    const g = el?.getContext("2d");
    if (!el || !g) return;
    const still = prefersReduced();
    const f = (field.current ??= new Field());
    const t0 = performance.now();
    if (!f.dots.length) f.reset(now.text, shift);
    else f.settle(now.text, shift, t0, still);

    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const W = pitch * board;
    const H = pitch * 11;
    el.width = Math.round(W * dpr);
    el.height = Math.round(H * dpr);
    g.setTransform(dpr, 0, 0, dpr, 0, 0);

    const paint = (t: number) => {
      g.clearRect(0, 0, W, H);
      g.fillStyle = tone;
      if (grid) {
        g.globalAlpha = 0.115;
        for (let r = 0; r < 11; r++)
          for (let c = 0; c < board; c++) {
            g.beginPath();
            g.arc((c + 0.5) * pitch, (r + 0.5) * pitch, pitch * 0.3, 0, Math.PI * 2);
            g.fill();
          }
      }
      for (const d of f.dots) {
        const o = Math.max(0, Math.min(1, d.fade.value(t)));
        if (o < 0.001) continue;
        const cx = (d.c.value(t) + 0.5) * pitch;
        const cy = (d.r.value(t) + 2 + 0.5) * pitch;
        const s = pitch * 0.74 * d.scale.value(t);
        g.globalAlpha = 0.14 * o; // the soft light round each lit dot
        g.beginPath();
        g.arc(cx, cy, s * 1.1, 0, Math.PI * 2);
        g.fill();
        g.globalAlpha = o;
        g.beginPath();
        g.arc(cx, cy, s / 2, 0, Math.PI * 2);
        g.fill();
      }
      g.globalAlpha = 1;
    };
    const step = (t: number) => {
      paint(t);
      if (t - t0 < 1200) raf.current = requestAnimationFrame(step);
      else {
        f.sweep();
        paint(t);
      }
    };
    cancelAnimationFrame(raf.current);
    if (still) {
      f.sweep();
      paint(t0);
    } else raf.current = requestAnimationFrame(step);
    return () => cancelAnimationFrame(raf.current);
  }, [now.text, shift, pitch, board, tone, grid]);

  return (
    <div ref={wrap} className={className} style={{ width: "100%" }}>
      {label ? (
        <p key={i} className="dot-amount-label" style={{ color: tone }}>
          {now.label}
        </p>
      ) : null}
      <button
        type="button"
        className="dot-amount-board"
        onClick={onTap}
        disabled={!onTap}
        aria-label={`${now.label}: ${now.text}`}
        style={{ display: "block", width: pitch * board, height: pitch * 11, margin: align === "left" ? 0 : "0 auto", padding: 0, border: 0, background: "none", cursor: onTap ? "pointer" : "default" }}
      >
        <canvas ref={canvas} aria-hidden style={{ display: "block", width: pitch * board, height: pitch * 11 }} />
      </button>
    </div>
  );
}
