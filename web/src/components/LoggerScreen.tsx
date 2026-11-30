// The app's real Home (the Logger tab), scrolled down to every payment, drawn in code for the page: the top bar of
// LoggerHomeView (the heading, the live dot, your memoji), then "Every payment" with its filters (FilterScroller) and
// the list by day, each row as TxnRow draws it on Till's black (TxnIcon's line tile and the badge for where it was
// caught). Laid out in the app's own points on a 393-wide screen and scaled to the phone it sits in. The payments are
// an illustration; every label and every piece is the app's. A payment that logs drops in at the top of Today.
import { useLayoutEffect, useRef, useState } from "react";
import memoji from "../assets/memoji.webp";

const W = 393;
/* Till's tokens */
const INK = "#F5F5F7", INK2 = "#8F9099", INK3 = "#5A5B63", GROUND = "#0A0A0C";

export type Cat = "food" | "drinks" | "groceries" | "travel" | "bills" | "shopping" | "fun" | "health";
export type Src = "HDFC SMS" | "Apple Pay" | "HDFC Email" | "Screenshot" | "UPI";
export type Pay = { id: string | number; who: string; amt: number; src: Src; cat: Cat; time: string; share?: { of: number; group: string; by: string } };

const LABEL: Record<Cat, string> = { food: "Food", drinks: "Drinks", groceries: "Groceries", travel: "Travel", bills: "Bills", shopping: "Shopping", fun: "Fun", health: "Health" };

/* SF Symbols in their line form (LineIcon draws the outline of each category's symbol), on a 24 grid */
const CAT_ICON: Record<Cat, string> = {
  food: "M8 3v7.5M5.6 3v4.6a2.4 2.4 0 0 0 4.8 0V3M8 10.5V21M16.5 21V3c-1.9 1.2-3 3.4-3 6.2v3.6h3",
  drinks: "M7 3h10l-.6 5.4a4.4 4.4 0 0 1-8.8 0zM12 12.8V20M8.4 20.6h7.2",
  groceries: "M2.8 4h2.6l2.4 11.2h10.4l2-8H6.6M9.6 19.6a.6.6 0 1 0 0-.1M17 19.6a.6.6 0 1 0 0-.1",
  travel: "M4 16.6v-4.2l1.8-5a1.6 1.6 0 0 1 1.5-1.1h9.4a1.6 1.6 0 0 1 1.5 1.1l1.8 5v4.2zM4 16.6V19M20 16.6V19M4.4 12.4h15.2M7.4 14.4h.2M16.4 14.4h.2",
  bills: "M13.4 2.8 5.2 13.4h6.2l-1 7.8 8.4-10.8h-6.4z",
  shopping: "M5 8h14l-1 12.6H6zM8.6 8V6.6a3.4 3.4 0 0 1 6.8 0V8",
  fun: "M3.6 7.4h16.8v3a1.8 1.8 0 0 0 0 3.2v3H3.6v-3a1.8 1.8 0 0 0 0-3.2zM14.6 7.6v9",
  health: "M4 7.6h16v11.6H4zM9.2 7.6V5.2h5.6v2.4M12 10.6v5.4M9.3 13.3h5.4",
};
/* where it was caught: TxnIcon.sourceSymbol, as a small line glyph */
const SRC_ICON: Record<Src, string> = {
  "HDFC SMS": "M4.5 5.5h15v10h-9l-4 3.4v-3.4h-2z",
  "Apple Pay": "M8 8.2a5.4 5.4 0 0 1 0 7.6M11.6 5.8a9 9 0 0 1 0 12.4M15.2 3.4a12.4 12.4 0 0 1 0 17.2",
  "HDFC Email": "M3.6 6h16.8v12H3.6zM3.8 6.4l8.2 6.4 8.2-6.4",
  Screenshot: "M4 5.4h16v13.2H4zM4.4 15.8l4.6-4.4 3.6 3.4 2.6-2.4 4.4 4M15.2 9.2a.4.4 0 1 0 0-.1",
  UPI: "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h2.4M14 17h6M17.6 14H20M14 20h2.4",
};

const inr = (n: number) => `₹${Math.round(n).toLocaleString("en-IN")}`;
/** TxnRow's subtitle for an expense: where it came from, the time, the category; or your share of a group's */
const sub = (p: Pay) => (p.share ? `Your share of ${inr(p.share.of)} · ${p.share.group}` : `${p.src} · ${p.time} · ${LABEL[p.cat]}`);

/* the days before today (this month) */
const EARLIER: [string, Pay[]][] = [
  ["Yesterday", [
    { id: "y1", who: "Uber", amt: 286, src: "HDFC SMS", cat: "travel", time: "11:52 PM" },
    { id: "y2", who: "Toit", amt: 1450, src: "UPI", cat: "drinks", time: "9:14 PM", share: { of: 5800, group: "Friday plans", by: "A" } },
    { id: "y3", who: "Zepto", amt: 742, src: "Apple Pay", cat: "groceries", time: "6:30 PM" },
    { id: "y4", who: "Airtel", amt: 599, src: "HDFC Email", cat: "bills", time: "10:05 AM" },
  ]],
  ["26 Nov", [
    { id: "a1", who: "PVR INOX", amt: 820, src: "Screenshot", cat: "fun", time: "8:40 PM" },
    { id: "a2", who: "Apollo Pharmacy", amt: 365, src: "HDFC SMS", cat: "health", time: "1:12 PM" },
  ]],
];
/* what was already logged today before the page began */
const EARLY_TODAY: Pay[] = [
  { id: "t1", who: "Third Wave Coffee", amt: 280, src: "Apple Pay", cat: "drinks", time: "8:55 AM" },
  { id: "t2", who: "Namma Metro", amt: 60, src: "HDFC SMS", cat: "travel", time: "8:20 AM" },
];

function Row({ p, fresh }: { p: Pay; fresh?: boolean }) {
  return (
    <div className={`lg-row${fresh ? " lg-new" : ""}`}>
      <span className="lg-icon">
        <svg viewBox="0 0 24 24"><path d={CAT_ICON[p.cat]} fill="none" stroke="currentColor" strokeWidth="1.3" strokeLinecap="round" strokeLinejoin="round" /></svg>
        {p.share ? (
          <i className="lg-badge lg-person">{p.share.by}</i>
        ) : (
          <i className="lg-badge"><svg viewBox="0 0 24 24"><path d={SRC_ICON[p.src]} fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" /></svg></i>
        )}
      </span>
      <span className="lg-txt"><b>{p.who}</b><small>{sub(p)}</small></span>
      <b className="lg-amt">−{inr(p.amt)}</b>
    </div>
  );
}

/** `today`: what has logged today, newest first (the page adds to it); the newest drops in when `fresh` is set. */
export default function LoggerScreen({ today, fresh }: { today: Pay[]; fresh?: string | number }) {
  const box = useRef<HTMLDivElement>(null);
  const [fit, setFit] = useState({ k: 1, h: 852 });
  useLayoutEffect(() => {
    const el = box.current?.parentElement;
    if (!el) return;
    const size = () => { const k = el.clientWidth / W || 1; setFit({ k, h: el.clientHeight / k }); };
    size();
    const ro = new ResizeObserver(size);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  const days: [string, Pay[]][] = [["Today", [...today, ...EARLY_TODAY]], ...EARLIER];

  return (
    <div ref={box} className="lg" style={{ transform: `scale(${fit.k})`, height: fit.h }} aria-hidden="true">
      <style>{css}</style>
      <i className="lg-lift" />
      {/* the status bar */}
      <div className="lg-sb">
        <b>9:41</b>
        <i className="lg-isl" />
        <svg viewBox="0 0 66 13" className="lg-sbi"><path d="M1 10h3v3H1zM6 7.5h3V13H6zM11 5h3v8h-3zM16 2h3v11h-3z" fill="currentColor" /><path d="M27 5.6a9 9 0 0 1 12 0M29.6 8.4a5.2 5.2 0 0 1 6.8 0" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" /><circle cx="33" cy="11.3" r="1.5" fill="currentColor" /><rect x="44.5" y="1" width="20" height="11" rx="3.4" fill="none" stroke="currentColor" strokeOpacity=".4" /><rect x="46.5" y="3" width="14" height="7" rx="1.8" fill="currentColor" /></svg>
      </div>

      {/* the top bar: the tab's heading, the live dot, your memoji (it stands on nothing, as in the app) */}
      <div className="lg-top">
        <h3>Home</h3>
        <span className="lg-live"><i /><b>Live</b></span>
        <img className="lg-av" src={memoji} alt="" decoding="async" />
      </div>

      {/* every payment */}
      <div className="lg-list">
        <small className="lg-every">Every payment</small>
        <div className="lg-filters">
          <div className="lg-scroll">
            {["All", "Personal", "Shared", "Money in", "Recurring"].map((f) => <span key={f} data-on={f === "All" ? "1" : undefined}>{f}</span>)}
          </div>
          <span className="lg-search"><svg viewBox="0 0 24 24"><circle cx="10.6" cy="10.6" r="6" fill="none" stroke="currentColor" strokeWidth="2.2" /><path d="M15.2 15.2 20 20" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" /></svg></span>
        </div>
        {days.map(([day, rows]) => (
          <section key={day}>
            <h4>{day.toUpperCase()}</h4>
            {rows.map((p) => <Row key={p.id} p={p} fresh={p.id === fresh} />)}
          </section>
        ))}
      </div>

      {/* the ground under the floating tab bar: nothing scrolls behind it */}
      <i className="lg-floor" />
      <div className="lg-tabs">
        <span><svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" strokeWidth="1.9" /><path d="M12 7.2l2.3 1.3v2.6L12 12.4l-2.3-1.3V8.5zM8.4 12.9l2.3 1.3v2.6l-2.3 1.3-2.3-1.3v-2.6zM15.6 12.9l2.3 1.3v2.6l-2.3 1.3-2.3-1.3v-2.6z" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinejoin="round" /></svg></span>
        <span data-on="1"><svg viewBox="0 0 24 24"><path d="M4.5 10.2 12 3.8l7.5 6.4V19a1 1 0 0 1-1 1H14.6v-5.4H9.4V20H5.5a1 1 0 0 1-1-1z" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round" /></svg></span>
        <span><svg viewBox="0 0 24 24"><path d="M6.5 5.2h11M5 8.2h14M4.6 11h14.8a1 1 0 0 1 1 1v6.6a1 1 0 0 1-1 1H4.6a1 1 0 0 1-1-1V12a1 1 0 0 1 1-1z" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" /></svg></span>
      </div>
      <i className="lg-home" />
    </div>
  );
}

const SF = `-apple-system,BlinkMacSystemFont,"SF Pro Text","Inter Tight",system-ui,sans-serif`;
const css = `
.lg{position:absolute;left:0;top:0;width:${W}px;transform-origin:0 0;overflow:hidden;background:${GROUND};color:${INK};font-family:${SF};-webkit-font-smoothing:antialiased;line-height:1.2;text-align:left}
.lg *{box-sizing:border-box}
.lg i{font-style:normal;display:block}
.lg small{display:block;font-size:13px;font-weight:500;color:${INK2}}
.lg-lift{position:absolute;left:50%;top:59px;width:840px;height:600px;margin-left:-420px;transform:translateY(30px);background:radial-gradient(closest-side,#17171C,${GROUND});pointer-events:none}

.lg-sb{position:relative;z-index:2;height:59px;display:flex;align-items:center;justify-content:space-between;padding:4px 30px 0 52px;background:${GROUND}}
.lg-sb b{font-size:17px;font-weight:600;letter-spacing:-.02em}
.lg-isl{position:absolute;left:50%;top:11px;width:126px;height:37px;margin-left:-63px;border-radius:20px;background:#000}
.lg-sbi{width:66px;height:13px}

.lg-top{position:relative;z-index:2;display:flex;align-items:center;gap:10px;height:44px;margin-top:6px;padding:0 16px 0 24px}
.lg-top h3{margin:0;flex:1;font-size:35px;font-weight:700;letter-spacing:-.98px;color:#fff;line-height:44px}
.lg-live{display:flex;align-items:center;gap:7px;padding:0 4px;font-size:13px;font-weight:600;color:${INK2}}
.lg-live i{position:relative;width:7px;height:7px;border-radius:50%;background:#2F6BFF}
.lg-live i::after{content:"";position:absolute;inset:0;border-radius:50%;background:#2F6BFF;animation:lg-pulse 1.8s cubic-bezier(.33,0,.67,1) infinite}
@keyframes lg-pulse{from{transform:scale(1);opacity:.7}to{transform:scale(3.6);opacity:0}}
.lg-av{width:58px;height:58px;margin:-7px 0;object-fit:contain;display:block}

.lg-list{position:relative;padding:22px 16px 0}
.lg-every{padding-left:8px}
.lg-filters{display:flex;gap:6px;margin-top:10px}
.lg-scroll{flex:1;min-width:0;display:flex;gap:4px;padding:4px;border-radius:21px;background:rgba(255,255,255,.055);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.07);overflow:hidden;white-space:nowrap}
.lg-scroll span{flex:none;height:34px;padding:0 16px;border-radius:17px;display:grid;place-items:center;font-size:13px;font-weight:600;color:${INK2}}
.lg-scroll span[data-on]{background:${INK};color:${GROUND}}
.lg-search{flex:none;width:42px;height:42px;border-radius:50%;display:grid;place-items:center;background:rgba(255,255,255,.055);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.07);color:${INK}}
.lg-search svg{width:16px;height:16px}
.lg-list h4{margin:0;padding:18px 0 2px 4px;font-size:12px;font-weight:600;letter-spacing:.5px;color:${INK3}}
.lg-row{display:flex;align-items:center;gap:12px;min-height:60px;padding:0 4px}
.lg-new{animation:lg-in .62s cubic-bezier(.2,.85,.25,1.06) both}
@keyframes lg-in{from{min-height:0;height:0;opacity:0;transform:translateY(-10px)}to{min-height:60px;height:60px;opacity:1;transform:none}}
.lg-icon{position:relative;flex:none;width:42px;height:42px;margin-right:4px;border-radius:50%;display:grid;place-items:center;background:rgba(255,255,255,.07);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.1);color:${INK}}
.lg-icon>svg{width:17px;height:17px}
.lg-badge{position:absolute;right:-5px;bottom:-5px;width:20px;height:20px;border-radius:50%;display:grid !important;place-items:center;background:#24242A;box-shadow:0 0 0 2px ${GROUND};color:${INK}}
.lg-badge svg{width:10px;height:10px}
.lg-person{background:#16868A;font-size:10px;font-weight:700;color:#fff}
.lg-txt{flex:1;min-width:0;display:flex;flex-direction:column;gap:2px}
.lg-txt b{font-size:15px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.lg-txt small{font-size:12px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.lg-amt{font-size:15px;font-weight:600;font-variant-numeric:tabular-nums;white-space:nowrap}

.lg-floor{position:absolute;left:0;right:0;bottom:0;height:116px;background:linear-gradient(rgba(10,10,12,0),${GROUND} 10px)}
.lg-tabs{position:absolute;left:50%;bottom:42px;transform:translateX(-50%);display:flex;gap:4px;padding:6px;border-radius:40px;background:#1C1C21;box-shadow:inset 0 0 0 .5px rgba(255,255,255,.1)}
.lg-tabs span{width:64px;height:52px;border-radius:26px;display:grid;place-items:center;color:${INK2}}
.lg-tabs span[data-on]{width:84px;background:${INK};color:${GROUND}}
.lg-tabs svg{width:23px;height:23px}
.lg-home{position:absolute;left:50%;bottom:8px;width:134px;height:5px;margin-left:-67px;border-radius:3px;background:#fff}
@media (prefers-reduced-motion:reduce){.lg *,.lg *::after{animation:none !important}}
`;
