// Construct Design · catena (its four sections, its close and its footer), made Veya Money's in the app's style.
// Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=catena

/**
 * VEYA MONEY · the page under the hero, adapted from Construct Design's Catena
 *
 *   /01  One screen for every payment: the app's real Home (the Logger tab) scrolled to every payment, drawn in code
 *        from its SwiftUI (components/LoggerScreen.tsx). Every 2.6 s a payment logs itself and drops in at the top
 *        of Today. Four cards, the four ways a payment comes in, hang on one line that runs into the phone: each
 *        payment starts as a pulse at card 01 and runs the whole line, past every card, to the phone.
 *   /02  Four things it does besides logging (the Groups tab; the Plan tab's money plan, investment plan and goals): outlined pebbles that settle
 *        against each other; one is filled, and the fill walks from one to the next.
 *   /03  Three promises, the three things people ask an expense tracker about (a bank login, an app reading their
 *        messages, their data sold), as three glowing blocks. Each is the app's own Privacy Policy.
 *   /04  Goals & plans, the Plan tab in detail: a ring you drag for the share of your pay that goes to needs (the
 *        Split by percent plan), four small cards (the ten money plans, the pots, goals, where savings go) and a bar
 *        that shows the split on a salary.
 *   /05  Wren: its drop on the stage (components/WrenDrop.tsx, ported from the app), and under it, following the drop's
 *        own phases, what you asked, the steps as they tick off, the answer writing itself and the card it becomes.
 *   /06  The questions people actually ask before they trust an app with their money, one open at a time.
 *   Then the close and the footer.
 *
 * Every word here is something the app does today; the amounts on the phone and the salary are illustrations.
 * Black grounds, the system face, white pills, one tint (the app's orange) for the line, the blocks and the ring.
 * Sections reveal when they arrive; everything pauses off screen. Reduced motion: every section in its final state.
 * Keyboard: everything pressable is a real button; the pebbles take the arrow keys, the ring is a slider.
 * The sounds are silent before a first gesture and under html[data-cd-mute="1"].
 */

import GlyphSmoke from "./components/GlyphSmoke";
import LoggerScreen, { type Pay } from "./components/LoggerScreen";
import WrenDrop, { type Phase } from "./components/WrenDrop";
import { Fragment, useEffect, useRef, useState, type CSSProperties, type KeyboardEvent as RKeyboardEvent, type PointerEvent as RPointerEvent, type RefObject } from "react";

const ACCENT = "#FF5A1F";
const PAIR = "/design/websites/catena/pair.webp";

/** a tiny tick: silent before a first gesture, and when the page is muted */
function useTick(): Tick {
  const audio = useRef<AudioContext | null>(null);
  return (hz = 1400) => {
    if (typeof window === "undefined") return;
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
}

/* ------------------------------------------------------------------ small tools */
/**
 * `seen`: true while the element is in view of the box that scrolls (or of the window, with `flow`); its loops run
 * only then. `shown`: true once it has been in view, and from then on: what reveals stays revealed. (Taken back out
 * each time it left, a section at the edge of the screen blinked out and in again as the page scrolled.) Both start
 * true: nothing waits unseen.
 */
function useSeen(ref: RefObject<HTMLElement | null>, scroller: RefObject<HTMLElement | null>, flow: boolean) {
  const [seen, setSeen] = useState(true);
  const [shown, setShown] = useState(true);
  const told = useRef(false);
  useEffect(() => {
    const el = ref.current;
    if (!el || typeof IntersectionObserver === "undefined") return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const io = new IntersectionObserver(
      ([e]) => {
        const room = e.rootBounds ? e.rootBounds.height : window.innerHeight;
        // Seen once an eighth of it (or of the box, for a section taller than the box) shows. The thresholds are close
        // together on purpose: with a few coarse ones, a tall section on a phone could rest between two of them, in
        // view and never told so, and its heading stayed hidden.
        const now = e.isIntersecting && e.intersectionRect.height >= Math.min(e.boundingClientRect.height, room) * 0.12;
        setSeen(now);
        // The first word decides whether it starts hidden (below the fold); after that it can only come in.
        setShown((was) => (told.current ? was || now : now));
        told.current = true;
      },
      { root: flow ? null : scroller.current, threshold: Array.from({ length: 41 }, (_, i) => i / 100) },
    );
    io.observe(el);
    return () => io.disconnect();
  }, [ref, scroller, flow]);
  return { seen, shown };
}
type Tick = (hz?: number) => void;

const Arrow = ({ d = "ne" }: { d?: "ne" | "se" | "e" }) => (
  <svg viewBox="0 0 16 16" aria-hidden="true" className="ctn-ar" style={{ transform: d === "se" ? "rotate(90deg)" : d === "e" ? "rotate(45deg)" : undefined }}>
    <path d="M4.5 11.5 11.5 4.5M5.6 4.5h5.9v5.9" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
  </svg>
);
/* ------------------------------------------------------------------ /01 the phone */
/* each turn of the screen: a payment comes in from one of the four sources and logs itself, at the top of Today */
const ALERTS: Omit<Pay, "id" | "time">[] = [
  { src: "HDFC SMS", amt: 450, who: "Bombay Biryani", cat: "food" },
  { src: "Apple Pay", amt: 320, who: "Monsoon Coffee", cat: "drinks" },
  { src: "HDFC Email", amt: 1499, who: "City Broadband", cat: "bills" },
  { src: "Screenshot", amt: 600, who: "Swiggy Instamart", cat: "groceries" },
];
/** what has logged today after `flip` turns, newest first (the last three) */
const loggedToday = (flip: number): Pay[] => {
  const out: Pay[] = [];
  for (let k = flip; k > Math.max(0, flip - 3); k--) out.push({ ...ALERTS[(k - 1) % ALERTS.length], id: k, time: "9:41 AM" });
  return out;
};
/* the four ways a payment comes in (the app's auto-logging settings) */
const CARDS: [string, string][] = [
  ["Bank SMS", "A Shortcuts automation hands each bank alert to Veya the moment it lands."],
  ["Alert emails", "Copy a card or bank alert email and paste it in. It is read on the phone."],
  ["Apple Pay", "A Wallet automation logs each tap at the counter as it happens."],
  ["Screenshots", "Share a UPI receipt and it is read, the amount and the name."],
];
// how far each card is from the phone along the line, in seconds of the pulse (the line runs 01, 02, 03, 04, phone)
const REACH = [1.4, 0.97, 0.7, 0.38];
const WIRE = "M42.1 10.12H39.4Q38.4 10.12 38.4 11.12V23.4Q38.4 24.4 37.4 24.4H9.2Q8.2 24.4 8.2 23.4V5.3Q8.2 4.3 9.2 4.3H18.2";
type Wire = { d: string; stubs: string[]; dock: [number, number]; w: number; h: number; reach: number[] };
/** The line on a phone, where the cards stack above the phone: it runs down a rail on the cards' left, each card on a
 *  short stub, then across and down into the top of the phone. Measured from the page as laid out, so it fits however
 *  the text wraps. Like the desktop line it is drawn from the phone, so a pulse runs from a card's share of it to 0. */
function PhoneWire({ flip, travel, onWire }: { flip: number; travel: number; onWire: (w: Wire | null) => void }) {
  const svg = useRef<SVGSVGElement>(null);
  const [wire, setWire] = useState<Wire | null>(null);
  useEffect(() => {
    const el = svg.current, sec = el?.parentElement;
    if (!el || !sec) return;
    const mq = window.matchMedia("(max-width: 700px)");
    const measure = () => {
      if (!mq.matches) { setWire(null); onWire(null); return; }
      const lis = Array.from(sec.querySelectorAll<HTMLElement>(".ctn-cards li"));
      const ph = sec.querySelector<HTMLElement>(".ctn-ph");
      if (lis.length < 4 || !ph) return;
      // where an element sits in the section, by layout alone (no transforms, whatever its offset parent is)
      const at = (e: HTMLElement) => {
        let x = 0, y = 0, n: HTMLElement | null = e;
        while (n && n !== sec) { x += n.offsetLeft; y += n.offsetTop; n = n.offsetParent as HTMLElement | null; }
        if (n !== sec) { const a = e.getBoundingClientRect(), b = sec.getBoundingClientRect(); return { x: a.left - b.left, y: a.top - b.top }; }
        return { x, y };
      };
      const cq = sec.offsetWidth / 100, r = 2.4 * cq;
      const left = at(lis[0]).x, rail = left - 3.4 * cq;
      const ys = lis.map((li) => { const b = li.querySelector<HTMLElement>("b"); return b ? at(b).y + b.offsetHeight / 2 : at(li).y + 7 * cq; });
      const p = at(ph), cx = p.x + ph.offsetWidth / 2, top = p.y + 0.5, turn = top - 4.5 * cq;
      const d = `M${cx} ${top}V${turn + r}Q${cx} ${turn} ${cx - r} ${turn}H${rail + r}Q${rail} ${turn} ${rail} ${turn - r}V${ys[0] + r}Q${rail} ${ys[0]} ${rail + r} ${ys[0]}H${left}`;
      // seconds of pulse from each card's place on the line to the phone (the whole line takes 1.8 s)
      const head = top - turn + (cx - rail), total = head + (turn - ys[0]) + (left - rail);
      const reach = ys.map((y, i) => (i === 0 ? 1 : (head + (turn - y)) / total) * 1.8);
      const w: Wire = { d, stubs: ys.slice(1).map((y) => `M${rail} ${y}H${left}`), dock: [cx, top], w: sec.offsetWidth, h: sec.offsetHeight, reach };
      setWire(w); onWire(w);
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(sec);
    mq.addEventListener("change", measure);
    return () => { ro.disconnect(); mq.removeEventListener("change", measure); };
  }, [onWire]);
  return (
    <svg ref={svg} className="ctn-wire-m" viewBox={wire ? `0 0 ${wire.w} ${wire.h}` : undefined} width={wire?.w} height={wire?.h} aria-hidden="true">
      {wire ? (
        <>
          <path d={wire.d} className="ctn-m0" />
          {wire.stubs.map((st) => <path key={st} d={st} className="ctn-m0" />)}
          {flip > 0 ? <path key={flip} d={wire.d} pathLength={1} className="ctn-m1" style={{ "--from": -travel / wire.reach[0], "--dur": `${travel}s` } as CSSProperties} /> : null}
          <rect x={wire.dock[0] - 14} y={wire.dock[1] - 5} width="28" height="10" rx="5" className="ctn-m2" />
        </>
      ) : null}
    </svg>
  );
}

/** The four cards, the phone (the app's Home), and the line that strings them: every payment starts at card 01 (its
 *  number lights), runs the whole line lighting 02, 03 and 04 as it passes, and drops into the list when it reaches the
 *  phone. */
function AppStage({ on }: { on: boolean }) {
  const [flip, setFlip] = useState(0);
  useEffect(() => {
    if (!on || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const id = window.setInterval(() => { setFlip((f) => f + 1); }, 2600);
    return () => window.clearInterval(id);
  }, [on]);
  const a = ALERTS[(flip + ALERTS.length - 1) % ALERTS.length];
  // on a phone the cards stack and the line is drawn from where they really sit (see PhoneWire)
  const [phone, setPhone] = useState<Wire | null>(null);
  const reach = phone?.reach ?? REACH;
  // every payment runs the whole line: from card 01, past each card, into the phone
  const travel = reach[0];
  // the payment shows on the phone when the pulse gets there
  const [landed, setLanded] = useState(0);
  useEffect(() => {
    if (!flip) return;
    const id = window.setTimeout(() => setLanded(flip), travel * 1000);
    return () => window.clearTimeout(id);
  }, [flip, travel]);
  return (
    <>
      <svg className="ctn-wire" viewBox="0 0 42.1 30" preserveAspectRatio="none" aria-hidden="true">
        <path d={WIRE} className="ctn-w0" />
        {flip > 0 ? <path key={flip} d={WIRE} pathLength={1} className="ctn-w1" style={{ "--from": -travel / REACH[0], "--dur": `${travel}s` } as CSSProperties} /> : null}
        <rect x="40.6" y="9.32" width="2.6" height="1.6" rx=".8" className="ctn-w2" />
      </svg>
      <PhoneWire flip={flip} travel={travel} onWire={setPhone} />
      <ul className="ctn-cards">
        {CARDS.map(([t, d], i) => (
          <li key={t} style={{ "--i": i } as CSSProperties}>
            <b>{t}</b>
            <span key={flip} className={flip > 0 && reach[i] <= travel ? "ctn-lit" : undefined} style={{ "--at": `${travel - reach[i]}s` } as CSSProperties}>{`0${i + 1}`}</span>
            <p>{d}</p>
          </li>
        ))}
      </ul>
      <div className="ctn-ph" role="img" aria-label={`The app's Home screen, scrolled to every payment${flip > 0 ? `: ${a.who}, ₹${a.amt.toLocaleString("en-IN")} from ${a.src}, just logged` : ""}`}>
        <div className="ctn-scr">
          <LoggerScreen today={loggedToday(landed)} fresh={landed || undefined} />
        </div>
      </div>
    </>
  );
}

/* ------------------------------------------------------------------ /02 the pebbles */
const PEBBLES = [
  { x: 41.4, y: 9.4, w: 23.2, h: 12.8, r: -27, t: ["Split with friends,", "settle by UPI"] },
  { x: 29.4, y: 22.4, w: 23.6, h: 13.2, r: 28, t: ["A money plan", "for your pay"] },
  { x: 48.6, y: 26.4, w: 24.4, h: 12.6, r: 70, t: ["An investment", "plan for you"] },
  { x: 12.4, y: 31, w: 23.8, h: 13.6, r: 0, t: ["Goals you save", "for together"] },
];
function Pebbles({ on, tick }: { on: boolean; tick: Tick }) {
  const box = useRef<HTMLDivElement>(null);
  const [active, setActive] = useState(1);
  const live = useRef({ active: 1, held: 0 });
  live.current.active = active;
  useEffect(() => {
    const el = box.current;
    if (!el || !on) return;
    const els = Array.from(el.querySelectorAll<HTMLElement>(".ctn-pe"));
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (reduced) return;
    // thrown in from apart, they settle against each other
    const cq = ((el.closest(".ctnp") as HTMLElement | null)?.offsetWidth || 1440) / 100;
    const at = els.map((e) => ({ x: e.offsetLeft / cq, y: e.offsetTop / cq })); // where each rests, in cqi (a phone lays them out differently)
    const mx = at.reduce((a, p) => a + p.x, 0) / at.length, my = at.reduce((a, p) => a + p.y, 0) / at.length;
    const st = at.map((p, i) => ({ x: (p.x - mx) * 0.42 + (i % 2 ? 3 : -3), y: (p.y - my) * 0.5 - 4, r: (i % 2 ? 1 : -1) * (14 + i * 4), vx: 0, vy: 0, vr: 0 }));
    let raf = 0, last = 0, t = 0;
    const frame = (now: number) => {
      const dt = Math.min(0.034, last ? (now - last) / 1000 : 0.016); last = now; t += dt;
      const A = at[live.current.active];
      st.forEach((s, i) => {
        const p = at[i];
        let tx = Math.sin(t * 0.7 + i * 1.9) * 0.22, ty = Math.cos(t * 0.6 + i * 1.3) * 0.2, trr = Math.sin(t * 0.5 + i * 2.2) * 0.7;
        if (i !== live.current.active) {
          const dx = p.x - A.x, dy = p.y - A.y, d = Math.hypot(dx, dy) || 1;
          const f = Math.max(0, 1 - d / 34) * 1.25;
          tx += (dx / d) * f; ty += (dy / d) * f; trr += (dx > 0 ? 1 : -1) * f * 1.6;
        }
        s.vx += (62 * (tx - s.x) - 9.5 * s.vx) * dt; s.vy += (62 * (ty - s.y) - 9.5 * s.vy) * dt; s.vr += (46 * (trr - s.r) - 8 * s.vr) * dt;
        s.x += s.vx * dt; s.y += s.vy * dt; s.r += s.vr * dt;
        const e = els[i].style;
        e.setProperty("--dx", `${s.x.toFixed(3)}cqi`); e.setProperty("--dy", `${s.y.toFixed(3)}cqi`); e.setProperty("--dr", `${s.r.toFixed(2)}deg`);
      });
      raf = requestAnimationFrame(frame);
    };
    raf = requestAnimationFrame(frame);
    const id = window.setInterval(() => { if (performance.now() > live.current.held) setActive((a) => (a + 1) % PEBBLES.length); }, 2100);
    return () => { cancelAnimationFrame(raf); window.clearInterval(id); els.forEach((e) => { e.style.removeProperty("--dx"); e.style.removeProperty("--dy"); e.style.removeProperty("--dr"); }); };
  }, [on]);
  const pick = (i: number, quiet?: boolean) => { live.current.held = performance.now() + 6000; if (i !== active) { setActive(i); if (!quiet) tick(1250 + i * 130); } };
  const onKey = (e: RKeyboardEvent<HTMLDivElement>) => {
    const d = e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : e.key === "ArrowLeft" || e.key === "ArrowUp" ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    const n = (active + d + PEBBLES.length) % PEBBLES.length;
    pick(n);
    box.current?.querySelectorAll<HTMLButtonElement>(".ctn-pe")[n]?.focus();
  };
  return (
    <div ref={box} className="ctn-pebs" role="group" aria-label="Four things it does" onKeyDown={onKey}>
      {PEBBLES.map((p, i) => (
        <button
          type="button"
          key={i}
          className="ctn-pe"
          data-on={i === active ? "1" : undefined}
          aria-pressed={i === active}
          onPointerEnter={(e) => { if (e.pointerType === "mouse") pick(i); }}
          onFocus={() => pick(i, true)}
          onClick={() => pick(i)}
          style={{ left: `${p.x}cqi`, top: `${p.y}cqi`, width: `${p.w}cqi`, height: `${p.h}cqi`, "--r": `${p.r}deg` } as CSSProperties}
        >
          <span>{p.t.map((l, k) => <i key={k}>{l}</i>)}</span>
        </button>
      ))}
    </div>
  );
}

/* ------------------------------------------------------------------ /03 the blocks */
const BLOCKS = [
  { n: "No", w: 15.2, t: ["bank login,", "ever"] },
  { n: "Only", w: 19.6, t: ["alerts you choose", "are ever read"] },
  { n: "Never", w: 23.8, t: ["sold, or shown", "to advertisers"] },
];
function Blocks({ shown }: { shown: boolean }) {
  return (
    <div className="ctn-blocks" data-off={shown ? undefined : "1"}>
      {BLOCKS.map((b, i) => (
        <div className="ctn-bl" key={i} style={{ width: `${b.w}cqi`, "--i": i } as CSSProperties}>
          <p className="ctn-bf"><b>{b.n}</b><span>{b.t.map((l, j) => <i key={j}>{l}</i>)}</span></p>
          <div className="ctn-bg" style={{ height: `${b.w}cqi` }}><i /></div>
        </div>
      ))}
    </div>
  );
}

/* ------------------------------------------------------------------ /04 the ring */
const RIDERS = [
  "M8 2.6 12.6 4.4v3.3c0 2.8-1.9 4.9-4.6 5.7-2.7-.8-4.6-2.9-4.6-5.7V4.4z",
  "M8 3a5 5 0 1 0 0 10A5 5 0 0 0 8 3zm0 2.4V8l1.8 1.2",
  "M3.4 9.6c0-3.6 2.6-6 8.8-6.2.2 5.6-2 8.8-5.6 8.8-1.9 0-3.2-1.1-3.2-2.6zM3 13c1.4-2.6 3.4-4.4 6-5.6",
];
function Ring({ on, tick, onVal }: { on: boolean; tick: Tick; onVal?: (v: number) => void }) {
  const [val, setVal] = useState(62);
  useEffect(() => { onVal?.(val); }, [val, onVal]);
  const live = useRef({ held: 0, val: 62, drag: false, i: 0 });
  live.current.val = val;
  const svg = useRef<SVGSVGElement>(null);
  useEffect(() => {
    if (!on) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    // by itself it tries a few splits, easing from one to the next
    const goals = [62, 44, 71, 55];
    let raf = 0, goal = live.current.val, last = 0, wait = 0.9;
    const frame = (now: number) => {
      const dt = Math.min(0.05, last ? (now - last) / 1000 : 0.016); last = now;
      if (performance.now() > live.current.held && !live.current.drag) {
        wait -= dt;
        if (wait <= 0) { live.current.i = (live.current.i + 1) % goals.length; goal = goals[live.current.i]; wait = 2.3; }
        const v = live.current.val + (goal - live.current.val) * (1 - Math.exp(-dt / 0.28));
        if (Math.abs(v - live.current.val) > 0.02) { live.current.val = v; setVal(v); }
      } else { goal = live.current.val; wait = 1.2; }
      raf = requestAnimationFrame(frame);
    };
    raf = requestAnimationFrame(frame);
    return () => cancelAnimationFrame(raf);
  }, [on]);
  const set = (v: number) => {
    const n = Math.max(5, Math.min(95, Math.round(v)));
    live.current.held = performance.now() + 6000;
    if (n !== Math.round(live.current.val)) tick(900 + n * 9);
    live.current.val = n; setVal(n);
  };
  const fromPointer = (e: RPointerEvent<SVGSVGElement>) => {
    const b = svg.current?.getBoundingClientRect();
    if (!b) return;
    const a = Math.atan2(e.clientX - (b.left + b.width / 2), -(e.clientY - (b.top + b.height / 2)));
    // the gauge starts at 7 o'clock and runs clockwise
    let f = (a - START) / (Math.PI * 2);
    f = ((f % 1) + 1) % 1;
    // the gap at the foot belongs to whichever end is nearer
    set(f > SWEEP ? (f - SWEEP < (1 - SWEEP) / 2 ? 95 : 5) : (f / SWEEP) * 100);
  };
  const onKey = (e: RKeyboardEvent<SVGSVGElement>) => {
    const d = e.key === "ArrowRight" || e.key === "ArrowUp" ? 1 : e.key === "ArrowLeft" || e.key === "ArrowDown" ? -1 : 0;
    if (e.key === "Home") { e.preventDefault(); set(5); return; }
    if (e.key === "End") { e.preventDefault(); set(95); return; }
    if (!d) return;
    e.preventDefault();
    set(Math.round(val) + d * (e.shiftKey ? 10 : 1));
  };
  const R = 38, CIRC = 2 * Math.PI * R;
  const f = (val / 100) * SWEEP; // of the full turn
  const head = START + f * Math.PI * 2;
  const at = (ang: number, r = R): [number, number] => [50 + Math.sin(ang) * r, 50 - Math.cos(ang) * r];
  const r2 = (n: number) => Math.round(n * 100) / 100;
  const [hx, hy] = at(head);
  return (
    <svg
      ref={svg}
      viewBox="0 0 100 100"
      className="ctn-ring"
      role="slider"
      tabIndex={0}
      aria-label="Share of your pay for needs"
      aria-valuemin={5}
      aria-valuemax={95}
      aria-valuenow={Math.round(val)}
      aria-valuetext={`${Math.round(val)} percent for needs`}
      onKeyDown={onKey}
      onPointerDown={(e) => { live.current.drag = true; e.currentTarget.setPointerCapture(e.pointerId); fromPointer(e); }}
      onPointerMove={(e) => { if (live.current.drag) fromPointer(e); }}
      onPointerUp={() => { live.current.drag = false; }}
      onPointerCancel={() => { live.current.drag = false; }}
    >
      {/* the pale run before the start, where the riders wait */}
      <circle cx="50" cy="50" r={R} fill="none" stroke="var(--ctn-pale)" strokeWidth="9.6" strokeLinecap="round" strokeDasharray={`${r2(CIRC * 0.13)} ${r2(CIRC)}`} transform={`rotate(${r2((START * 180) / Math.PI - 90 - 0.16 * 360)} 50 50)`} />
      <circle cx="50" cy="50" r={R} fill="none" stroke="rgba(255,255,255,.07)" strokeWidth="9.6" strokeLinecap="round" strokeDasharray={`${r2(CIRC * SWEEP)} ${r2(CIRC)}`} transform={`rotate(${r2((START * 180) / Math.PI - 90)} 50 50)`} />
      <circle cx="50" cy="50" r={R} fill="none" stroke="var(--ctn-acc)" strokeWidth="9.6" strokeLinecap="round" strokeDasharray={`${r2(CIRC * f)} ${r2(CIRC)}`} transform={`rotate(${r2((START * 180) / Math.PI - 90)} 50 50)`} />
      {/* the riders: three small discs that travel with the head of the arc, each a little behind the last */}
      {RIDERS.map((d, i) => {
        // each a fixed step behind the bead; when the arc is short they wait in line on the pale stub, never on top of each other
        const [x, y] = at(head - (0.27 + i * 0.235));
        return (
          <g key={i} transform={`translate(${r2(x)} ${r2(y)})`}>
            <circle r="4.1" fill={i === 0 ? "#fff" : i === 1 ? "#7C1450" : "#ffb98a"} />
            <path d={d} transform="translate(-3.2 -3.2) scale(.4)" fill="none" stroke={i === 1 ? "#fff" : "#1a1a1a"} strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
          </g>
        );
      })}
      <circle cx={r2(hx)} cy={r2(hy)} r="5.6" fill="#fff" />
      <circle cx={r2(hx)} cy={r2(hy)} r="2" fill="var(--ctn-acc)" />
      <text x="50" y="49" textAnchor="middle" className="ctn-rv">{Math.round(val)}%</text>
      <text x="50" y="57.5" textAnchor="middle" className="ctn-rl">for needs</text>
    </svg>
  );
}
const START = (-140 * Math.PI) / 180, SWEEP = 280 / 360;
const MINI: [string, string][] = [
  ["Ten money plans", "50/30/20, envelopes, save first, kakeibo, debt payoff and more."],
  ["Pots you shape", "Each budget is a pot as big as what's in it. Drag to merge, tap to feed."],
  ["Goals with a date", "Set the amount and the day, see what it takes a month, share it."],
  ["Where savings go", "Your plan's savings split across equity, debt, gold and cash, to fit you."],
];
const inr = (n: number) => `₹${n.toLocaleString("en-IN")}`;
const PAY = 60000;
/** The ring, the four small cards, and what the split means on a real balance: the bar and the two sums follow the ring. */
function Split({ on, tick }: { on: boolean; tick: Tick }) {
  const [share, setShare] = useState(62);
  const pc = Math.round(share), needs = (pc * PAY) / 100;
  return (
    <>
      <div className="ctn-gauge">
        <Ring on={on} tick={tick} onVal={setShare} />
        <p>Split by percent: drag the ring. The rest is for wants and savings.</p>
      </div>
      <div className="ctn-col">
        <ul className="ctn-mini">
          {MINI.map(([t, d], i) => (
            <li key={t} style={{ "--i": i } as CSSProperties}><b>{t}</b><span>{i + 1}</span><p>{d}</p></li>
          ))}
        </ul>
        <div className="ctn-bar">
          <p><span>On a salary of {inr(PAY)}</span><b>{pc} / {100 - pc}</b></p>
          <div className="ctn-track"><i style={{ width: `${share.toFixed(1)}%` }} /></div>
          <p className="ctn-legs"><span><i />Needs<b>{inr(needs)}</b></span><span><i />Wants and savings<b>{inr(PAY - needs)}</b></span></p>
        </div>
      </div>
    </>
  );
}



/* ------------------------------------------------------------------ the sections */
const page = { "--ctn-acc": ACCENT } as CSSProperties;
const none: RefObject<HTMLElement | null> = { current: null };

/** /01, which sits right under the hero. */
export function OneScreen({ href = "#download" }: { href?: string }) {
  const s1 = useRef<HTMLElement>(null);
  const v1 = useSeen(s1, none, true);
  const tick = useTick();
  return (
    <div className="ctnp" style={page}>
      <style>{css}</style>
      <section ref={s1} id="logs-itself" className="ctn-s ctn-s1" data-off={v1.shown ? undefined : "1"}>
        <span className="ctn-no"><i>/</i>01</span>
        <h2 className="ctn-h2"><em>One screen</em> for every<br />payment you make</h2>
        <p className="ctn-sub">Every alert lands here, tidied.<br />Nothing to type.</p>
        <AppStage on={v1.seen} />
        <div className="ctn-side">
          <p>Pay with GPay, PhonePe, a card or cash. Check it at lunch: it is already there.</p>
          <a className="ctn-pill" href={href} onClick={() => tick(1700)}>Download<Arrow d="se" /></a>
        </div>
      </section>
    </div>
  );
}

/* ------------------------------------------------------------------ /05 Wren */
/* what you might ask, the steps it shows, and the answer that becomes a card (the app's three ways in; the figures are an illustration) */
const ASKS = [
  { q: "Am I over budget?", steps: ["Reading November's spending", "Checking your money plan", "Comparing each pot"],
    a: "Not yet. You've used ₹18,400 of the ₹24,000 for wants, with 2 days left. Eating out is the closest, at 92%.", card: ["Left for wants", "₹5,600"] },
  { q: "How much can I spend today?", steps: ["Reading today's payments", "Checking what's left in your plan", "Setting bills aside"],
    a: "About ₹1,450 keeps you on plan today. That already sets aside ₹599 for Airtel, due tomorrow.", card: ["Safe to spend today", "₹1,450"] },
  { q: "What's due this week?", steps: ["Looking at your bills", "Checking your EMIs", "Adding them up"],
    a: "Three things, ₹21,198 in all: rent on the 1st, your bike EMI on the 3rd and Airtel on the 4th.", card: ["Due this week", "₹21,198"] },
];
/** Wren at work, as on the app's Wren screen: the drop (with its stage), and under it what you said, the steps as they
 *  tick off, the answer typing itself out and the card it becomes. Everything follows the drop's own phases. */
function WrenStage() {
  const [st, setSt] = useState<{ p: Phase; n: number }>({ p: "idle", n: 0 });
  const ask = ASKS[st.n % ASKS.length], p = st.p;
  const heard = p !== "idle", working = p === "working", said = p === "speaking" || p === "done";
  const status = p === "idle" ? "Ask about your own money" : p === "listening" ? "Listening" : working ? "Working" : p === "speaking" ? "Writing" : "Done";
  return (
    <div className="ctn-w5">
      <WrenDrop className="ctn-w5drop" stage onPhase={(ph, n) => setSt({ p: ph, n })} />
      <div className="ctn-wsay" data-p={p} aria-live="off">
        <span className="ctn-wst" key={`t${st.n}${p}`}><i />{status}</span>
        {!heard ? (
          <div className="ctn-wideas">{ASKS.map((x, i) => <span key={x.q} data-on={i === st.n % ASKS.length ? "1" : undefined}>{x.q}</span>)}</div>
        ) : (
          <>
            <p className="ctn-wq" key={`q${st.n}`}>{ask.q.split(" ").map((w, i) => <Fragment key={i}><span style={{ "--i": i } as CSSProperties}>{w}</span>{" "}</Fragment>)}</p>
            {working ? (
              <ol className="ctn-wsteps" key={`s${st.n}`}>{ask.steps.map((x, i) => <li key={x} style={{ "--i": i } as CSSProperties}>{x}</li>)}</ol>
            ) : said ? (
              <span className="ctn-wfold">{ask.steps.length} steps · 2.4 s</span>
            ) : null}
            {said ? <p className="ctn-wa" key={`a${st.n}`} data-all={p === "done" ? "1" : undefined}>{ask.a.split(" ").map((w, i) => <Fragment key={i}><span style={{ "--i": i } as CSSProperties}>{w}</span>{" "}</Fragment>)}</p> : null}
            {p === "done" ? <div className="ctn-wcard" key={`c${st.n}`}><small>{ask.card[0]}</small><b>{ask.card[1]}</b><span>Keep</span></div> : null}
          </>
        )}
      </div>
    </div>
  );
}

/* ------------------------------------------------------------------ /06 the questions */
/* what people ask before they trust an app with their money, answered from what the app does */
const FAQS: [string, string][] = [
  ["Does Veya need my bank login?", "No. It never asks for net banking or a bank password. It reads the alerts your bank already sends you for every payment."],
  ["How can it read bank SMS on an iPhone?", "iOS doesn't let apps read your messages, so you set up a Shortcuts automation once: when a bank SMS arrives, it hands that one message to Veya. A Wallet automation does the same for Apple Pay, and alert emails you can paste in."],
  ["I pay with GPay, PhonePe and Paytm. Will those show up?", "Yes. Whichever app you pay with, your bank sends an alert for the debit, and that alert is what Veya reads. You can also share a payment screenshot."],
  ["What about cash?", "Log it in a few taps with the keypad and its quick amounts, or scan the bill."],
  ["Who can see my spending?", "Only you. People in a group see that group's expenses and your share of them, nothing else. Your data is never sold or shared with advertisers, and you can export it or delete your account at any time."],
  ["What does Wren see when I ask it something?", "Your iPhone answers what it can on its own. For the rest, Wren gets a short summary your phone puts together: this month's spending by category, your budgets, plan and goals, bills and EMIs due, and group balances. Never your messages or statements."],
  ["Can I split with friends who don't have the app?", "Yes. Add them to a group by name and keep track for them. When they get the app, an invite link or QR code lets them join and pick who they are. Settling up opens your UPI app (GPay, PhonePe, Paytm or BHIM); Veya never moves money itself."],
  ["Is it on Android?", "No. Veya Money is an iPhone app, for iOS 18 and later."],
];
/** One answer open at a time. Opening and closing are one motion: the row's height eases open (grid rows 0fr to 1fr,
 *  so it is exact for any length of answer) while the answer fades and settles in, and the plus turns to a cross. */
function Faqs({ tick }: { tick: Tick }) {
  const [open, setOpen] = useState<number | null>(0);
  return (
    <div className="ctn-faq">
      {FAQS.map(([q, a], i) => {
        const on = open === i;
        return (
          <div className="ctn-fq" key={q} data-open={on ? "1" : undefined}>
            <h3>
              <button type="button" id={`ctn-fq-${i}`} aria-expanded={on} aria-controls={`ctn-fa-${i}`}
                onClick={() => { setOpen(on ? null : i); tick(on ? 1100 : 1300); }}>
                <span>{q}</span><i aria-hidden="true" />
              </button>
            </h3>
            <div className="ctn-fa" id={`ctn-fa-${i}`} role="region" aria-labelledby={`ctn-fq-${i}`} inert={!on}>
              <div><p>{a}</p></div>
            </div>
          </div>
        );
      })}
    </div>
  );
}

/** /02 to /06, the close and the footer. */
export function MoreSections({ href = "#download", brand = "Veya Money" }: { href?: string; brand?: string }) {
  const s2 = useRef<HTMLElement>(null), s3 = useRef<HTMLElement>(null), s4 = useRef<HTMLElement>(null);
  const s5 = useRef<HTMLElement>(null), s6 = useRef<HTMLElement>(null);
  const v2 = useSeen(s2, none, true), v3 = useSeen(s3, none, true), v4 = useSeen(s4, none, true);
  const v5 = useSeen(s5, none, true), v6 = useSeen(s6, none, true);
  const tick = useTick();
  const toRing = () => { tick(1500); document.querySelector<SVGSVGElement>(".ctnp .ctn-ring")?.focus(); };
  return (
    <div className="ctnp" style={page}>
      {/* ------------------------------------------------ /02 the features */}
      <section ref={s2} id="inside" className="ctn-s ctn-s2" data-off={v2.shown ? undefined : "1"}>
        <span className="ctn-no"><i>/</i>02</span>
        <h2 className="ctn-h2">More in the app,<br /><em>from the same month</em></h2>
        <div className="ctn-side2">
          <p>Groups to split with friends, and the Plan tab: a money plan for your pay, an investment plan that fits you, and goals you save for together.</p>
          <a className="ctn-pill" href={href} onClick={() => tick(1700)}>Get the app<Arrow d="se" /></a>
        </div>
        <Pebbles on={v2.seen} tick={tick} />
      </section>

      {/* ------------------------------------------------ /03 the promises */}
      <section ref={s3} id="promises" className="ctn-s ctn-s3" data-off={v3.shown ? undefined : "1"}>
        <span className="ctn-no"><i>/</i>03</span>
        <h2 className="ctn-h2">Three promises<br /><em>built into the app</em></h2>
        <div className="ctn-side2">
          <p>Your money stays your business. These are how Veya works, not lines in an ad.</p>
          <a className="ctn-pill" href="#logs-itself" onClick={() => tick(1500)}>How it reads alerts<Arrow d="se" /></a>
        </div>
        <Blocks shown={v3.shown} />
      </section>

      {/* ------------------------------------------------ /04 the split, and the close */}
      <section ref={s4} id="split" className="ctn-s ctn-s4" data-off={v4.shown ? undefined : "1"}>
        <span className="ctn-no"><i>/</i>04</span>
        <h2 className="ctn-h2"><em>Goals &amp; plans,</em><br />one tab for what's next</h2>
        <div className="ctn-side2">
          <p>Pick a money plan, shape your budgets by hand and save toward goals, alone or with friends. Veya checks every rupee against it, all month.</p>
          <button type="button" className="ctn-pill" onClick={toRing}>Try the split<Arrow d="se" /></button>
        </div>
        <Split on={v4.seen} tick={tick} />
      </section>

      {/* ------------------------------------------------ /05 Wren */}
      <section ref={s5} id="wren" className="ctn-s ctn-s5" data-off={v5.shown ? undefined : "1"}>
        <span className="ctn-no"><i>/</i>05</span>
        <h2 className="ctn-h2">Wren,<br /><em>ask your own money</em></h2>
        <div className="ctn-side2">
          <p>Ask out loud or type. Wren works it out from your own month, shows its steps, and writes the answer as a card you can keep.</p>
          <a className="ctn-pill" href={href} onClick={() => tick(1700)}>Get the app<Arrow d="se" /></a>
        </div>
        <WrenStage />
      </section>

      {/* ------------------------------------------------ /06 the questions */}
      <section ref={s6} id="faq" className="ctn-s ctn-s6" data-off={v6.shown ? undefined : "1"}>
        <div className="ctn-faqgrid">
          <div>
            <span className="ctn-no"><i>/</i>06</span>
            <h2 className="ctn-h2">Questions<br /><em>people actually ask</em></h2>
            <div className="ctn-side2">
              <p>Straight answers to what people want to know before they trust an app with their money.</p>
              <a className="ctn-pill" href={href} onClick={() => tick(1700)}>Get the app<Arrow d="se" /></a>
            </div>
          </div>
          <Faqs tick={tick} />
        </div>
      </section>

      {/* ------------------------------------------------ the close and the footer */}
      <section className="ctn-s ctn-s7">
        {/* the hero's ground: the splash's glyph smoke, calmer where the words are */}
        <GlyphSmoke className="ctn-esmoke" />
        <span className="ctn-ecalm" aria-hidden="true" />
        <div className="ctn-end" id="download">
          <h2>Let&rsquo;s get you<br />set up.</h2>
          <a className="ctn-cta" href={href} onClick={() => tick(1700)}>Download on the App Store<Arrow /></a>
          <img src={PAIR} alt="" loading="lazy" decoding="async" />
        </div>
        <footer className="ctn-foot">
          <span className="ctn-logo">{brand}</span>
          <p>{brand} never moves your money, and it is not a bank.</p>
          <span><a href="/legal/terms">Terms</a> · <a href="/legal/privacy">Privacy</a> · <a href="/legal/help">Help</a> · © 2026 {brand}</span>
        </footer>
      </section>
    </div>
  );
}

const css = `
.ctnp{container-type:inline-size;position:relative;width:100%;isolation:isolate;
  --ctn-pale:#ffc2a6;--ctn-g1:#111114;--ctn-g2:#19191c;--ctn-mut:rgba(255,255,255,.44);--D:-apple-system,BlinkMacSystemFont,"SF Pro Display","Inter Tight",system-ui,sans-serif;
  background:#0A0A0C;color:#fff;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","Inter Tight",system-ui,sans-serif;line-height:1.35;-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}
/* its own ground rules, so it is the same page with or without a CSS reset under it */
.ctnp,.ctnp *,.ctnp *::before,.ctnp *::after{box-sizing:border-box}
:where(.ctnp) button{font:inherit;color:inherit;letter-spacing:inherit;border:0;border-radius:0;background:none;margin:0;padding:0;cursor:pointer;text-align:inherit;-webkit-appearance:none;appearance:none}
:where(.ctnp) :where(p,h2,ul,li,footer,section){margin:0;padding:0;font-weight:inherit}
:where(.ctnp) :where(h2){font-size:inherit}
:where(.ctnp) :where(img,svg){display:block;max-width:none}
:where(.ctnp) :where(a){color:inherit;text-decoration:none}
:where(.ctnp) b{font-weight:bolder}
:where(.ctnp) li{list-style:none}
:where(.ctnp) :where(i,em){font-style:normal}
:where(.ctnp) small{font-size:inherit}
.ctnp button:focus-visible,.ctnp a:focus-visible,.ctnp .ctn-ring:focus-visible{outline:2px solid #fff;outline-offset:3px}
.ctnp .ctn-ar{width:1em;height:1em;flex:none}
/* ---------------------------------------------------------------- sections */
.ctnp .ctn-s{position:relative;padding:4.2cqi 2.7cqi 0 9.1cqi}
.ctnp .ctn-no{position:absolute;left:2.7cqi;top:4.45cqi;font-size:1.3cqi;font-weight:500;letter-spacing:-.01em}
.ctnp .ctn-no i{color:var(--ctn-acc);margin-right:.08cqi}
.ctnp .ctn-h2{font-family:var(--D);font-weight:400 !important;font-size:2.02cqi;line-height:1.23;letter-spacing:-.005em;text-transform:uppercase}
.ctnp .ctn-h2 em{color:var(--ctn-mut)}
.ctnp .ctn-pill{display:inline-flex;align-items:center;gap:1.1cqi;height:2.42cqi;padding:0 1.1cqi 0 1.3cqi !important;border-radius:2cqi;background:var(--ctn-acc) !important;color:#fff !important;font-size:1.02cqi;font-weight:500;transition:transform .2s cubic-bezier(.3,1.4,.5,1),filter .2s}
.ctnp .ctn-pill:hover{filter:brightness(1.08);transform:translateY(-1px)}
.ctnp .ctn-side2{position:absolute;left:9.1cqi;top:14cqi;width:25.6cqi}
.ctnp .ctn-side2 p{font-size:1.24cqi;line-height:1.33;font-weight:500;letter-spacing:-.005em}
.ctnp .ctn-side2 .ctn-pill{margin-top:2.4cqi}
/* what is below the fold when it arrives: text rises, each thing after the last */
.ctnp .ctn-h2,.ctnp .ctn-sub,.ctnp .ctn-side,.ctnp .ctn-side2,.ctnp .ctn-gauge,.ctnp .ctn-end>*{transition:opacity .8s cubic-bezier(.2,.7,.2,1),transform 1s cubic-bezier(.2,.8,.2,1)}
.ctnp .ctn-s[data-off] .ctn-h2,.ctnp .ctn-s[data-off] .ctn-sub,.ctnp .ctn-s[data-off] .ctn-side,.ctnp .ctn-s[data-off] .ctn-side2,.ctnp .ctn-s[data-off] .ctn-gauge{opacity:0;transform:translate3d(0,2.2cqi,0)}
.ctnp .ctn-sub,.ctnp .ctn-side,.ctnp .ctn-side2{transition-delay:.12s}

/* /01 */
.ctnp .ctn-s1{background:var(--ctn-g1);--h:54.4cqi}
.ctnp .ctn-sub{margin-top:2.7cqi;font-size:1.3cqi;line-height:1.3;font-weight:500;letter-spacing:-.005em}
.ctnp .ctn-cards{position:absolute;left:9.1cqi;top:20.5cqi;width:36cqi;height:30cqi}
.ctnp .ctn-cards li{position:absolute;width:17.2cqi;padding:1.15cqi 1.05cqi 1.2cqi;border-radius:1.25cqi;background:var(--ctn-g2);transition:opacity .7s cubic-bezier(.2,.7,.2,1),transform .9s cubic-bezier(.2,.9,.25,1.08),background .25s;transition-delay:calc(var(--i)*.11s + .15s)}
.ctnp .ctn-cards li:nth-child(1){left:18.2cqi;top:0}
.ctnp .ctn-cards li:nth-child(2){left:0;top:9.6cqi;width:16.4cqi}
.ctnp .ctn-cards li:nth-child(3){left:0;top:20.6cqi;width:17.6cqi}
.ctnp .ctn-cards li:nth-child(4){left:19.2cqi;top:20.6cqi;width:16.6cqi}
.ctnp .ctn-cards li:hover{background:#2a2a2a}
.ctnp .ctn-s[data-off] .ctn-cards li{opacity:0;transform:translate3d(-2cqi,2.6cqi,0)}
.ctnp .ctn-cards b{display:block;font-family:var(--D);font-weight:500;font-size:1.25cqi;letter-spacing:-.005em;padding-right:2cqi}
.ctnp .ctn-cards span{position:absolute;right:1cqi;top:1.1cqi;width:1.56cqi;height:1.56cqi;border-radius:50%;background:#fff;color:#0a0a0a;display:grid;place-items:center;font-size:.72cqi;font-weight:600;font-variant-numeric:tabular-nums}
.ctnp .ctn-cards p{margin-top:.72cqi;font-size:.96cqi;line-height:1.33;color:#e4e4e4}
.ctnp .ctn-side{position:absolute;right:2.7cqi;top:12.2cqi;width:18.8cqi}
.ctnp .ctn-side p{font-size:1.3cqi;line-height:1.3;font-weight:500;letter-spacing:-.005em}
.ctnp .ctn-side .ctn-pill{margin-top:3.3cqi;margin-left:8.8cqi}

/* the line the cards hang on: from card 01 past the others into the phone; each payment runs all of it, 01 to the phone */
.ctnp .ctn-wire{position:absolute;left:9.1cqi;top:20.5cqi;width:42.1cqi;height:30cqi;overflow:visible;pointer-events:none;transition:opacity .8s .3s}
.ctnp .ctn-s[data-off] .ctn-wire{opacity:0}
.ctnp .ctn-wire-m{display:none}
.ctnp .ctn-m0{fill:none;stroke:rgba(255,255,255,.22);stroke-width:1}
.ctnp .ctn-m1{fill:none;stroke:var(--ctn-acc);stroke-width:3;stroke-linecap:round;stroke-dasharray:.07 1.3;animation:ctn-pulse var(--dur,1.8s) linear both;filter:drop-shadow(0 0 5px var(--ctn-acc))}
.ctnp .ctn-m2{fill:var(--ctn-g1);stroke:rgba(255,255,255,.55);stroke-width:1}
.ctnp .ctn-w0{fill:none;stroke:rgba(255,255,255,.22);stroke-width:.07}
.ctnp .ctn-w1{fill:none;stroke:var(--ctn-acc);stroke-width:.2;stroke-linecap:round;stroke-dasharray:.09 1.3;animation:ctn-pulse var(--dur,1.4s) linear both;filter:drop-shadow(0 0 .35cqi var(--ctn-acc))}
.ctnp .ctn-w2{fill:var(--ctn-g1);stroke:rgba(255,255,255,.55);stroke-width:.07}
/* from the card it came in through (--from, a share of the line) back to the phone, where the line starts */
@keyframes ctn-pulse{0%{stroke-dashoffset:var(--from,-1);opacity:1}92%{opacity:1}100%{stroke-dashoffset:.09;opacity:0}}
.ctnp .ctn-lit{animation:ctn-lit .85s cubic-bezier(.2,.8,.2,1) both;animation-delay:var(--at)}
@keyframes ctn-lit{0%{background:#fff;color:#0a0a0a;transform:scale(1)}22%{background:var(--ctn-acc);color:#fff;transform:scale(1.3)}100%{background:#fff;color:#0a0a0a;transform:scale(1)}}
/* the phone: everything inside is in em, one em = one cqi on a desktop */
.ctnp .ctn-ph{position:absolute;left:51.2cqi;top:11.7cqi;width:18.6em;height:38.6em;font-size:1cqi;border-radius:3.1em;background:#060606;padding:.56em;box-shadow:0 0 0 1px #3c3c3c,inset 0 0 0 1.5px #2a2a2a,0 3em 5em -2em rgba(0,0,0,.8);transition:opacity .8s,transform 1.1s cubic-bezier(.2,.85,.25,1.04);transition-delay:.1s;color:#F5F5F7}
.ctnp .ctn-s[data-off] .ctn-ph{opacity:0;transform:translate3d(0,3.4em,0)}
.ctnp .ctn-scr{position:relative;width:100%;height:100%;border-radius:2.6em;background:#0A0A0C;overflow:hidden;isolation:isolate}

/* /02 */
.ctnp .ctn-s2{background:#000;--h:50.5cqi}
.ctnp .ctn-pebs{position:absolute;right:3.2cqi;top:8.6cqi;width:61cqi;height:40cqi}
.ctnp .ctn-pe{position:absolute !important;border:1px solid #fff !important;border-radius:9cqi;display:grid !important;place-items:center;will-change:transform;--dx:0cqi;--dy:0cqi;--dr:0deg;
  transform:translate(-50%,-50%) translate(var(--dx),var(--dy)) rotate(calc(var(--r) + var(--dr)))}
.ctnp .ctn-pe span{transform:rotate(calc((var(--r) + var(--dr)) * -1));display:flex;flex-direction:column;align-items:center;font-family:var(--D);font-weight:400;font-size:1.72cqi;line-height:1.17;letter-spacing:-.003em;white-space:nowrap;pointer-events:none}
.ctnp .ctn-pe[data-on]{background:#fff !important;color:#0a0a0a !important}
.ctnp .ctn-s[data-off] .ctn-pe{opacity:0}
.ctnp .ctn-pe{transition:background .35s,color .35s,opacity .5s}

/* /03 */
.ctnp .ctn-s3{background:#000;--h:51cqi}
/* each section is at least a full screen: its composition (laid out in cqi, --h tall) sits in the middle of it */
.ctnp .ctn-s1,.ctnp .ctn-s2,.ctnp .ctn-s3{height:max(var(--h),100svh);--lift:max(0px,calc((100svh - var(--h)) / 2))}
.ctnp .ctn-s1>*,.ctnp .ctn-s2>*,.ctnp .ctn-s3>*{translate:0 var(--lift)}
/* pinned to the bottom, so it moves up by the same amount to stay in the composition */
.ctnp .ctn-s3>.ctn-blocks{translate:0 calc(var(--lift) * -1)}
.ctnp .ctn-blocks{position:absolute;right:2.7cqi;bottom:4.2cqi;display:flex;align-items:flex-end;gap:3.4cqi}
.ctnp .ctn-bl{position:relative;display:flex;flex-direction:column;align-items:flex-end}
.ctnp .ctn-bf{display:flex;flex-direction:column;align-items:flex-end;padding:0 1.1cqi 1cqi 0 !important;margin-right:-.1cqi !important;border-right:1px solid rgba(255,255,255,.6);min-height:12.4cqi;transition:opacity .7s,transform .9s cubic-bezier(.2,.8,.2,1);transition-delay:calc(var(--i)*.16s + .25s)}
.ctnp .ctn-bf b{font-family:var(--D);font-weight:300;font-size:4.3cqi;line-height:1;letter-spacing:-.02em;font-variant-numeric:tabular-nums}
.ctnp .ctn-bf span{display:flex;flex-direction:column;align-self:flex-start;margin:1cqi 0 0 1.6cqi;font-size:.96cqi;line-height:1.32;white-space:nowrap}
.ctnp .ctn-bg{position:relative;width:100%;border-radius:32% / 32%;margin-top:-3.1cqi;
  background:radial-gradient(58% 54% at 50% 62%,#050200 0,#1c0c02 22%,color-mix(in srgb,var(--ctn-acc) 46%,#000) 52%,var(--ctn-acc) 88%,color-mix(in srgb,var(--ctn-acc) 86%,#fff) 100%);
  box-shadow:0 0 5cqi -1cqi color-mix(in srgb,var(--ctn-acc) 55%,transparent),inset 0 0 1.4cqi color-mix(in srgb,var(--ctn-acc) 80%,#fff);
  transform-origin:50% 100%;transition:transform 1.25s cubic-bezier(.2,.9,.22,1.06),opacity .6s;transition-delay:calc(var(--i)*.16s + .1s)}
.ctnp .ctn-bg i{position:absolute;left:25%;right:25%;bottom:0;height:49%;border:1.5px dashed rgba(255,255,255,.92);border-bottom:0;border-radius:32% 32% 0 0 / 38% 38% 0 0}
.ctnp .ctn-blocks[data-off] .ctn-bg{transform:scale(.34);opacity:0}
.ctnp .ctn-blocks[data-off] .ctn-bf{opacity:0;transform:translate3d(0,2cqi,0)}
.ctnp .ctn-bg::after{content:"";position:absolute;inset:0;border-radius:inherit;background:radial-gradient(40% 30% at 50% 4%,rgba(255,255,255,.2),rgba(255,255,255,0));animation:ctn-breathe 3.2s ease-in-out infinite;animation-delay:calc(var(--i)*-.9s)}
@keyframes ctn-breathe{0%,100%{opacity:.35}50%{opacity:1}}

/* /04 */
.ctnp .ctn-s4{background:var(--ctn-g1);--h:44cqi}
.ctnp .ctn-s4,.ctnp .ctn-s5{height:max(var(--h),100svh);--lift:max(0px,calc((100svh - var(--h)) / 2))}
.ctnp .ctn-s4>*,.ctnp .ctn-s5>*{translate:0 var(--lift)}

/* /05 Wren: the drop on its stage, and under it what you said, the steps, the answer and its card */
.ctnp .ctn-s5{background:#000;--h:54cqi}
.ctnp .ctn-w5{position:absolute;left:44cqi;top:3.4cqi;width:50cqi;display:flex;flex-direction:column;align-items:center}
.ctnp .ctn-w5drop{display:block;width:100%;height:30cqi}
.ctnp .ctn-wsay{width:34cqi;min-height:17cqi;margin-top:.6cqi;display:flex;flex-direction:column;align-items:center;text-align:center}
.ctnp .ctn-wst{display:inline-flex;align-items:center;gap:.6cqi;font-size:.92cqi;font-weight:600;color:var(--ctn-mut);animation:ctn-wfade .4s ease both}
.ctnp .ctn-wst i{width:.55cqi;height:.55cqi;border-radius:50%;background:#2F6BFF}
.ctnp .ctn-wsay[data-p="idle"] .ctn-wst i,.ctnp .ctn-wsay[data-p="done"] .ctn-wst i{background:var(--ctn-mut)}
.ctnp .ctn-wideas{display:flex;flex-wrap:wrap;justify-content:center;gap:.6cqi;margin-top:1.4cqi}
.ctnp .ctn-wideas span{padding:.55cqi 1cqi;border-radius:2cqi;background:#19191c;box-shadow:inset 0 0 0 1px rgba(255,255,255,.08);font-size:.92cqi;font-weight:500;color:rgba(255,255,255,.7);animation:ctn-wfade .5s ease both}
.ctnp .ctn-wideas span[data-on]{background:#fff;color:#0b0b0c}
.ctnp .ctn-wq{margin-top:1cqi !important;font-family:var(--D);font-size:1.75cqi;font-weight:600;letter-spacing:-.015em;line-height:1.2}
.ctnp .ctn-wq span{display:inline-block;animation:ctn-word .32s cubic-bezier(.2,.9,.3,1) both;animation-delay:calc(var(--i) * .3s)}
.ctnp .ctn-wsteps{list-style:none;margin:1.1cqi 0 0 !important;padding:0 !important;display:flex;flex-direction:column;gap:.5cqi;align-items:flex-start}
.ctnp .ctn-wsteps li{display:flex;align-items:center;gap:.7cqi;font-size:.98cqi;font-weight:500;color:rgba(255,255,255,.8);animation:ctn-wfade .35s ease both;animation-delay:calc(var(--i) * .8s)}
.ctnp .ctn-wsteps li::before{content:"";width:.9cqi;height:.9cqi;border-radius:50%;box-shadow:inset 0 0 0 1.5px #2F6BFF;animation:ctn-wtick .3s ease both;animation-delay:calc(var(--i) * .8s + .7s)}
@keyframes ctn-wtick{to{background:#2F6BFF;box-shadow:inset 0 0 0 1.5px #2F6BFF}}
.ctnp .ctn-wfold{margin-top:.8cqi;font-size:.86cqi;font-weight:500;color:var(--ctn-mut);animation:ctn-wfade .4s ease both}
.ctnp .ctn-wa{margin-top:.9cqi !important;font-size:1.08cqi;line-height:1.38;font-weight:500;color:rgba(255,255,255,.88)}
.ctnp .ctn-wa span{display:inline-block;animation:ctn-word .32s cubic-bezier(.2,.9,.3,1) both;animation-delay:calc(var(--i) * .074s)}
.ctnp .ctn-wa[data-all] span{animation:none}
@keyframes ctn-word{from{opacity:0;filter:blur(6px)}to{opacity:1;filter:none}}
@keyframes ctn-wfade{from{opacity:0;transform:translateY(.4cqi)}to{opacity:1;transform:none}}
.ctnp .ctn-wcard{margin-top:1.2cqi;width:100%;display:grid;grid-template-columns:1fr auto;align-items:center;padding:1cqi 1.1cqi;border-radius:1.3cqi;background:#19191c;box-shadow:inset 0 0 0 1px rgba(255,255,255,.08);text-align:left;animation:ctn-wcard .5s cubic-bezier(.3,1.4,.5,1) both}
.ctnp .ctn-wcard small{grid-column:1;font-size:.86cqi;font-weight:500;color:var(--ctn-mut)}
.ctnp .ctn-wcard b{grid-column:1;font-family:var(--D);font-size:1.6cqi;font-weight:600;letter-spacing:-.02em}
.ctnp .ctn-wcard span{grid-column:2;grid-row:1 / span 2;padding:.5cqi 1.1cqi;border-radius:2cqi;background:#fff;color:#0b0b0c;font-size:.92cqi;font-weight:600}
@keyframes ctn-wcard{from{opacity:0;transform:translateY(1cqi) scale(.96)}to{opacity:1;transform:none}}

/* /06 the questions: the heading on the left, the answers open one at a time on the right */
/* top-anchored (about centred with one answer open), so opening and closing never move the questions above */
.ctnp .ctn-s6{background:var(--ctn-g1);min-height:100svh;padding-top:max(4.2cqi,calc(50svh - 22cqi));padding-bottom:4.2cqi}
.ctnp .ctn-faqgrid{position:relative;display:grid;grid-template-columns:34.9cqi 1fr;align-items:start}
.ctnp .ctn-s6 .ctn-no{left:-6.4cqi;top:.28cqi}
.ctnp .ctn-s6 .ctn-side2{position:static;margin-top:4.9cqi}
.ctnp .ctn-faq{display:flex;flex-direction:column;border-top:1px solid rgba(255,255,255,.12);transition:opacity .8s .2s,transform 1s cubic-bezier(.2,.8,.2,1) .2s}
.ctnp .ctn-s[data-off] .ctn-faq{opacity:0;transform:translate3d(0,2.2cqi,0)}
.ctnp .ctn-fq{border-bottom:1px solid rgba(255,255,255,.12)}
.ctnp .ctn-fq h3{margin:0;font:inherit}
.ctnp .ctn-fq button{width:100%;display:flex;align-items:center;justify-content:space-between;gap:2cqi;padding:1.45cqi 0 !important;font-size:1.3cqi;font-weight:500;letter-spacing:-.005em;text-align:left;color:rgba(255,255,255,.86) !important;transition:color .3s}
.ctnp .ctn-fq button:hover,.ctnp .ctn-fq[data-open] button{color:#fff !important}
.ctnp .ctn-fq i{position:relative;flex:none;width:2.2cqi;height:2.2cqi;border-radius:50%;background:#fff;transition:transform .5s cubic-bezier(.3,1.3,.5,1)}
.ctnp .ctn-fq i::before,.ctnp .ctn-fq i::after{content:"";position:absolute;left:50%;top:50%;width:.9cqi;height:1.5px;margin:-.75px 0 0 -.45cqi;background:var(--ctn-acc)}
.ctnp .ctn-fq i::after{transform:rotate(90deg)}
.ctnp .ctn-fq[data-open] i{transform:rotate(135deg)}
/* the answer: its row eases from 0fr to 1fr (exact for any length); the text fades and settles a beat behind */
.ctnp .ctn-fa{display:grid;grid-template-rows:0fr;transition:grid-template-rows .5s cubic-bezier(.22,.9,.24,1)}
.ctnp .ctn-fq[data-open] .ctn-fa{grid-template-rows:1fr}
.ctnp .ctn-fa>div{min-height:0;overflow:hidden}
.ctnp .ctn-fa p{max-width:44cqi;padding:0 0 1.6cqi !important;font-size:1.08cqi;line-height:1.45;color:rgba(255,255,255,.74);opacity:0;transform:translateY(-.5cqi);transition:opacity .25s ease,transform .4s cubic-bezier(.22,.9,.24,1)}
.ctnp .ctn-fq[data-open] .ctn-fa p{opacity:1;transform:none;transition:opacity .4s ease .1s,transform .5s cubic-bezier(.22,.9,.24,1) .05s}

/* the close and the footer */
.ctnp .ctn-s7{background:#0A0A0C;padding-top:0;padding-bottom:0;overflow:hidden;isolation:isolate}
.ctnp .ctn-esmoke{z-index:0}
.ctnp .ctn-ecalm{position:absolute;inset:0;z-index:0;pointer-events:none;
  background:radial-gradient(40% 42% at 50% 44%,rgba(10,10,12,.85),rgba(10,10,12,.45) 62%,transparent 100%),linear-gradient(180deg,rgba(10,10,12,.7),transparent 22%,transparent 76%,rgba(10,10,12,.75))}
.ctnp .ctn-gauge{position:absolute;left:43.8cqi;top:12.8cqi;width:19cqi;border-radius:2.2cqi;background:var(--ctn-g2);padding:1.3cqi 1.4cqi 1.7cqi}
.ctnp .ctn-ring{display:block;width:100%;aspect-ratio:1;cursor:grab;touch-action:none;border-radius:50%;-webkit-user-select:none;user-select:none}
.ctnp .ctn-ring:focus:not(:focus-visible){outline:none}
.ctnp .ctn-ring:active{cursor:grabbing}
.ctnp .ctn-rv{font-family:"Red Hat Display",sans-serif;font-weight:400;font-size:12px;fill:#fff;letter-spacing:-.02em}
.ctnp .ctn-rl{font-family:"Manrope",sans-serif;font-weight:500;font-size:5.4px;fill:#e8e8e8}
.ctnp .ctn-gauge p{margin-top:.5cqi;font-size:1.08cqi;line-height:1.3;font-weight:500}
.ctnp .ctn-col{position:absolute;right:2.7cqi;top:12.8cqi;width:32cqi;display:grid;gap:1cqi}
.ctnp .ctn-mini{display:grid;grid-template-columns:1fr 1fr;gap:1cqi}
.ctnp .ctn-bar{border-radius:1.25cqi;background:var(--ctn-g2);padding:1.1cqi 1.15cqi 1.2cqi;transition:opacity .7s .6s,transform .9s cubic-bezier(.2,.9,.25,1.08) .6s}
.ctnp .ctn-s[data-off] .ctn-bar{opacity:0;transform:translate3d(2cqi,2.4cqi,0)}
.ctnp .ctn-bar p{display:flex;justify-content:space-between;align-items:baseline}
.ctnp .ctn-bar p>span{font-size:.96cqi;color:#e4e4e4}
.ctnp .ctn-bar p>b{font-family:var(--D);font-weight:500;font-size:1.22cqi;font-variant-numeric:tabular-nums}
.ctnp .ctn-track{height:.9cqi;border-radius:1cqi;background:#3b3b3b;margin-top:.9cqi;overflow:hidden}
.ctnp .ctn-track i{display:block;height:100%;border-radius:1cqi;background:var(--ctn-acc)}
.ctnp .ctn-bar .ctn-legs{margin-top:.85cqi}
.ctnp .ctn-bar .ctn-legs span{display:inline-flex;align-items:center;gap:.5cqi;font-size:.92cqi;color:#fff}
.ctnp .ctn-legs i{width:.62cqi;height:.62cqi;border-radius:50%;background:var(--ctn-acc)}
.ctnp .ctn-legs span+span i{background:#8a8a8a}
.ctnp .ctn-bar .ctn-legs b{font-family:inherit;font-weight:600;font-size:inherit;font-variant-numeric:tabular-nums}
.ctnp .ctn-mini li{position:relative;padding:1.05cqi 1.05cqi 1.15cqi;border-radius:1.25cqi;background:var(--ctn-g2);transition:opacity .7s,transform .9s cubic-bezier(.2,.9,.25,1.08);transition-delay:calc(var(--i)*.12s + .2s)}
.ctnp .ctn-s[data-off] .ctn-mini li{opacity:0;transform:translate3d(2cqi,2.4cqi,0)}
.ctnp .ctn-mini b{display:block;font-family:var(--D);font-weight:500;font-size:1.22cqi;padding-right:2cqi}
.ctnp .ctn-mini span{position:absolute;right:1cqi;top:1.05cqi;width:1.4cqi;height:1.4cqi;border-radius:50%;background:var(--ctn-acc);display:grid;place-items:center;font-size:.72cqi;font-weight:600}
.ctnp .ctn-mini p{margin-top:.62cqi;font-size:.96cqi;line-height:1.33;color:#e4e4e4}
.ctnp .ctn-end{position:relative;z-index:1;margin:0 -2.7cqi 0 -9.1cqi;padding:6.4cqi 2.7cqi 5.4cqi;background:transparent;display:flex;flex-direction:column;align-items:center;text-align:center;overflow:hidden}
.ctnp .ctn-end h2{position:relative;z-index:1;font-family:var(--D);font-weight:500 !important;font-size:4.62cqi;line-height:1.07;letter-spacing:-.012em;text-shadow:0 .1cqi 1.6cqi rgba(0,0,0,.6)}
.ctnp .ctn-end .ctn-cta{position:relative;z-index:1;margin-top:2.4cqi;height:3cqi;font-size:1.3cqi;padding:0 1.3cqi 0 1.5cqi !important}
.ctnp .ctn-end img{position:absolute;left:50%;top:50%;width:64cqi;height:auto;transform:translate(-50%,-50%);opacity:.55;-webkit-mask-image:radial-gradient(closest-side,#000 30%,transparent 96%);mask-image:radial-gradient(closest-side,#000 30%,transparent 96%);pointer-events:none}
.ctnp .ctn-s[data-off] .ctn-end>h2,.ctnp .ctn-s[data-off] .ctn-end>button{opacity:1;transform:none}
.ctnp .ctn-foot{position:relative;z-index:1;margin:0 -2.7cqi 0 -9.1cqi;padding:1.5cqi 2.7cqi 1.7cqi;background:transparent;border-top:1px solid rgba(255,255,255,.12);display:flex;align-items:center;justify-content:space-between;font-size:.92cqi;color:#a6a6a6}
.ctnp .ctn-foot .ctn-logo{position:static;color:#fff;font-size:1.15cqi}


/* the app's look over Catena's: white pills, the tint only on their arrows; headings in the system face */
.ctnp .ctn-pill{background:#fff !important;color:#0b0b0c !important;font-weight:600}
.ctnp .ctn-pill .ctn-ar{color:var(--ctn-acc)}
.ctnp .ctn-h2{font-weight:600 !important;letter-spacing:-.01em}
.ctnp .ctn-cta{display:inline-flex;align-items:center;gap:.7cqi;border-radius:2cqi;background:#fff;color:#0b0b0c;font-weight:600;letter-spacing:-.005em;transition:transform .2s cubic-bezier(.3,1.4,.5,1)}
.ctnp .ctn-cta .ctn-ar{color:var(--ctn-acc)}
.ctnp .ctn-cta:active{transform:scale(.97)}
.ctnp .ctn-end h2{font-weight:700 !important;letter-spacing:-.03em}
.ctnp .ctn-logo{font-family:var(--D);font-weight:700;letter-spacing:-.02em}

@container (max-width:700px){
  .ctnp .ctn-s{padding:13cqi 5cqi 0}
  .ctnp .ctn-no{position:static;display:block;font-size:4.4cqi;margin-bottom:3cqi}
  .ctnp .ctn-h2{font-size:6.3cqi;line-height:1.2}
  .ctnp .ctn-pill{height:10.4cqi;font-size:3.9cqi;gap:3.4cqi;padding:0 4cqi 0 4.6cqi !important;border-radius:6cqi}
  .ctnp .ctn-side2,.ctnp .ctn-side{position:static;width:auto;margin-top:5cqi}
  .ctnp .ctn-side2 p,.ctnp .ctn-side p,.ctnp .ctn-sub{font-size:4.2cqi;line-height:1.4}
  .ctnp .ctn-side2 .ctn-pill,.ctnp .ctn-side .ctn-pill{margin:5cqi 0 0}
  .ctnp .ctn-sub{margin-top:4cqi}
  .ctnp .ctn-s1,.ctnp .ctn-s2,.ctnp .ctn-s3,.ctnp .ctn-s4,.ctnp .ctn-s5{height:auto;padding-bottom:14cqi;--lift:0px}
  .ctnp .ctn-s1>*,.ctnp .ctn-s2>*,.ctnp .ctn-s3>*,.ctnp .ctn-s4>*,.ctnp .ctn-s5>*,.ctnp .ctn-s3>.ctn-blocks{translate:none}
  .ctnp .ctn-w5{position:static;width:auto;margin-top:6cqi}
  .ctnp .ctn-w5drop{height:76cqi}
  .ctnp .ctn-wsay{width:auto;min-height:62cqi;margin-top:2cqi}
  .ctnp .ctn-wst{font-size:3.4cqi;gap:2cqi}.ctnp .ctn-wst i{width:2cqi;height:2cqi}
  .ctnp .ctn-wideas{gap:2cqi;margin-top:4cqi}.ctnp .ctn-wideas span{padding:2cqi 3.6cqi;border-radius:6cqi;font-size:3.5cqi}
  .ctnp .ctn-wq{font-size:6cqi;margin-top:3cqi !important}
  .ctnp .ctn-wsteps{gap:2cqi;margin-top:4cqi !important}.ctnp .ctn-wsteps li{font-size:3.8cqi;gap:2.4cqi}.ctnp .ctn-wsteps li::before{width:3.2cqi;height:3.2cqi}
  .ctnp .ctn-wfold{font-size:3.3cqi;margin-top:3cqi}
  .ctnp .ctn-wa{font-size:4.1cqi;margin-top:3cqi !important}
  .ctnp .ctn-wcard{margin-top:4cqi;padding:4cqi;border-radius:4.4cqi}.ctnp .ctn-wcard small{font-size:3.3cqi}.ctnp .ctn-wcard b{font-size:6cqi}.ctnp .ctn-wcard span{font-size:3.5cqi;padding:2cqi 4cqi;border-radius:6cqi}
  .ctnp .ctn-s6{min-height:0;display:block;padding-bottom:14cqi}
  .ctnp .ctn-faqgrid{display:block}
  .ctnp .ctn-s6 .ctn-no{position:static}
  .ctnp .ctn-s6 .ctn-side2{margin-top:5cqi}
  .ctnp .ctn-faq{margin-top:9cqi}
  .ctnp .ctn-fq button{font-size:4.4cqi;padding:5cqi 0 !important;gap:4cqi}
  .ctnp .ctn-fq i{width:8cqi;height:8cqi}
  .ctnp .ctn-fq i::before,.ctnp .ctn-fq i::after{width:3.2cqi;margin-left:-1.6cqi}
  .ctnp .ctn-fa p{max-width:none;font-size:3.9cqi;padding-bottom:5cqi !important}
  .ctnp .ctn-s7{padding-top:0}
  .ctnp .ctn-ph{position:relative;left:auto;top:auto;font-size:3.5cqi;margin:9cqi auto 0}
  .ctnp .ctn-cards{position:static;width:auto;height:auto;display:grid;gap:3cqi;margin-top:9cqi}
  .ctnp .ctn-cards li,.ctnp .ctn-cards li:nth-child(n){position:relative;left:auto;top:auto;width:auto;padding:4.4cqi 4.4cqi 4.8cqi;border-radius:4.4cqi}
  .ctnp .ctn-cards b,.ctnp .ctn-mini b{font-size:4.6cqi;padding-right:9cqi}
  .ctnp .ctn-cards span,.ctnp .ctn-mini span{right:4cqi;top:4.2cqi;width:6cqi;height:6cqi;font-size:2.8cqi}
  .ctnp .ctn-cards p,.ctnp .ctn-mini p{font-size:3.8cqi;margin-top:2cqi;line-height:1.4}
  .ctnp .ctn-pebs{position:relative;right:auto;top:auto;width:90cqi;height:112cqi;margin:6cqi 0 0}
  .ctnp .ctn-pe{border-radius:30cqi}
  .ctnp .ctn-pe:nth-child(1){left:50cqi !important;top:16cqi !important;width:66cqi !important;height:27cqi !important;--r:-10deg !important}
  .ctnp .ctn-pe:nth-child(2){left:40cqi !important;top:42.5cqi !important;width:66cqi !important;height:27cqi !important;--r:8deg !important}
  .ctnp .ctn-pe:nth-child(3){left:51cqi !important;top:69cqi !important;width:66cqi !important;height:27cqi !important;--r:-7deg !important}
  .ctnp .ctn-pe:nth-child(4){left:40cqi !important;top:95.5cqi !important;width:66cqi !important;height:27cqi !important;--r:9deg !important}
  .ctnp .ctn-pe span{font-size:4.5cqi}
  .ctnp .ctn-blocks{position:static;margin-top:10cqi;gap:3cqi;justify-content:space-between}
  .ctnp .ctn-bl:nth-child(1){width:23cqi !important}.ctnp .ctn-bl:nth-child(2){width:28.5cqi !important}.ctnp .ctn-bl:nth-child(3){width:33cqi !important}
  .ctnp .ctn-bl:nth-child(1) .ctn-bg{height:23cqi !important}.ctnp .ctn-bl:nth-child(2) .ctn-bg{height:28.5cqi !important}.ctnp .ctn-bl:nth-child(3) .ctn-bg{height:33cqi !important}
  .ctnp .ctn-bf{min-height:0;padding:0 2cqi 3cqi 0 !important;border-right:0}
  .ctnp .ctn-bf b{font-size:9.6cqi}
  .ctnp .ctn-bf span{margin:1.4cqi 0 0;font-size:2.9cqi;align-self:flex-end;align-items:flex-end;text-align:right}
  .ctnp .ctn-bg{margin-top:0}
  .ctnp .ctn-gauge{position:static;width:auto;margin-top:9cqi;border-radius:6cqi;padding:6cqi 12cqi 6cqi}
  .ctnp .ctn-gauge p{font-size:3.9cqi;margin-top:2cqi;text-align:center}
  .ctnp .ctn-wire{display:none}
  /* the phone's line: a rail down the cards' left, into the top of the phone */
  .ctnp .ctn-cards{padding-left:6.4cqi}
  .ctnp .ctn-wire-m{display:block;position:absolute;left:0;top:0;overflow:visible;pointer-events:none;transition:opacity .8s .3s}
  .ctnp .ctn-s[data-off] .ctn-wire-m{opacity:0}
  .ctnp .ctn-col{position:static;width:auto;gap:3cqi;margin-top:3cqi}
  .ctnp .ctn-mini{grid-template-columns:1fr;gap:3cqi}
  .ctnp .ctn-bar{border-radius:4.4cqi;padding:4.4cqi 4.4cqi 4.8cqi}
  .ctnp .ctn-bar p>span{font-size:3.8cqi}.ctnp .ctn-bar p>b{font-size:4.6cqi}
  .ctnp .ctn-track{height:3cqi;border-radius:3cqi;margin-top:3cqi}
  .ctnp .ctn-bar .ctn-legs{margin-top:3cqi}
  .ctnp .ctn-bar .ctn-legs span{font-size:3.4cqi;gap:1.6cqi}.ctnp .ctn-legs i{width:2.2cqi;height:2.2cqi}
  .ctnp .ctn-mini li{padding:4.4cqi 4.4cqi 4.8cqi;border-radius:4.4cqi}
  .ctnp .ctn-end{margin:0 -5cqi;padding:20cqi 5cqi 18cqi}
  .ctnp .ctn-end h2{font-size:9.6cqi}
  .ctnp .ctn-end .ctn-cta{height:11cqi;font-size:4.2cqi;margin-top:7cqi;padding:0 4.4cqi 0 5cqi !important}
  .ctnp .ctn-end img{width:150cqi}
  .ctnp .ctn-foot{margin:0 -5cqi;padding:6cqi 5cqi 8cqi;flex-direction:column;align-items:flex-start;gap:2.4cqi;font-size:3.2cqi}
  .ctnp .ctn-foot .ctn-logo{font-size:4.4cqi}

}
@media (prefers-reduced-motion:reduce){
  .ctnp *,.ctnp *::before,.ctnp *::after{animation:none !important;transition:none !important}
}
`;
