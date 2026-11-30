// The menu where the links don't fit (the hero on a phone, the following bar under 1080 px): a round button with
// two lines, and a sheet in the splash's style (the black, the system face, the white pill) with the sections.
import { useEffect, useRef, type CSSProperties } from "react";
import { BRAND, SECTIONS } from "../site";

/** The two-line button; `className` sizes it where it sits. */
export function MenuButton({ onOpen, className, tabIndex }: { onOpen: () => void; className?: string; tabIndex?: number }) {
  return (
    <button type="button" className={`mnu-btn ${className ?? ""}`} aria-label="Menu" aria-haspopup="dialog" onClick={onOpen} tabIndex={tabIndex}>
      <i /><i />
    </button>
  );
}

export function MenuSheet({ open, onClose, href }: { open: boolean; onClose: () => void; href: string }) {
  const close = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!open) return;
    const back = document.activeElement as HTMLElement | null;
    const html = document.documentElement;
    const was = html.style.overflow;
    html.style.overflow = "hidden";
    close.current?.focus({ preventScroll: true });
    const key = (e: KeyboardEvent) => { if (e.key === "Escape") onClose(); };
    window.addEventListener("keydown", key);
    return () => {
      html.style.overflow = was;
      window.removeEventListener("keydown", key);
      back?.focus?.({ preventScroll: true });
    };
  }, [open, onClose]);

  return (
    <div className="mnu" data-open={open ? "1" : undefined} role="dialog" aria-modal="true" aria-label="Menu" aria-hidden={!open} inert={!open}>
      <style>{css}</style>
      <div className="mnu-top">
        <a className="mnu-brand" href="#top" onClick={onClose}>{BRAND}</a>
        <button ref={close} type="button" className="mnu-btn mnu-x" aria-label="Close the menu" onClick={onClose}><i /><i /></button>
      </div>
      <nav className="mnu-links" aria-label="Sections">
        {SECTIONS.map(([label, to], i) => (
          <a key={to} href={to} onClick={onClose} style={{ "--i": i } as CSSProperties}>
            <span>/ 0{i + 1}</span>{label}
          </a>
        ))}
      </nav>
      <a className="mnu-cta" href={href} onClick={onClose}>
        Download
        <svg viewBox="0 0 16 16" aria-hidden="true"><path d="M5 11 11 5M6 5h5v5" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </a>
    </div>
  );
}

const css = `
.mnu-btn{position:relative;display:grid;place-content:center;gap:5px;width:44px;height:44px;border-radius:50%;border:1px solid rgba(255,255,255,.7);background:none;color:#fff;padding:0;cursor:pointer;-webkit-appearance:none;appearance:none;flex:none}
.mnu-btn i{display:block;width:16px;height:1.5px;border-radius:1px;background:currentColor;transition:transform .34s cubic-bezier(.3,1.4,.5,1)}
.mnu-btn:active{transform:scale(.94)}
.mnu-btn:focus-visible,.mnu a:focus-visible{outline:2px solid #fff;outline-offset:3px}
.mnu-x i:first-child{transform:translateY(3.25px) rotate(45deg)}
.mnu-x i:last-child{transform:translateY(-3.25px) rotate(-45deg)}

.mnu{position:fixed;inset:0;z-index:80;display:flex;flex-direction:column;padding:max(18px,env(safe-area-inset-top)) 22px max(24px,env(safe-area-inset-bottom));
  background:rgba(10,10,12,.94);-webkit-backdrop-filter:blur(22px) saturate(1.3);backdrop-filter:blur(22px) saturate(1.3);color:#fff;
  font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","Inter Tight",system-ui,sans-serif;-webkit-font-smoothing:antialiased;
  opacity:0;visibility:hidden;transition:opacity .32s cubic-bezier(.2,.8,.2,1),visibility 0s .32s}
.mnu[data-open]{opacity:1;visibility:visible;transition:opacity .32s cubic-bezier(.2,.8,.2,1)}
.mnu a{color:inherit;text-decoration:none}
.mnu-top{display:flex;align-items:center;justify-content:space-between;min-height:44px}
.mnu-brand{font-family:-apple-system,BlinkMacSystemFont,"SF Pro Display","Inter Tight",system-ui,sans-serif;font-size:21px;font-weight:700;letter-spacing:-.02em}
.mnu-links{display:flex;flex-direction:column;margin:auto 0;padding:24px 0}
.mnu-links a{display:flex;align-items:baseline;gap:14px;padding:12px 0;border-bottom:1px solid rgba(255,255,255,.08);
  font-family:-apple-system,BlinkMacSystemFont,"SF Pro Display","Inter Tight",system-ui,sans-serif;font-size:clamp(30px,9vw,44px);font-weight:700;letter-spacing:-.03em;line-height:1.1;
  opacity:0;transform:translateY(14px);transition:opacity .3s,transform .3s}
.mnu-links a span{font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;font-size:13px;font-weight:500;letter-spacing:.02em;color:rgba(255,255,255,.42);min-width:34px}
.mnu-links a:active{color:rgba(255,255,255,.56)}
.mnu[data-open] .mnu-links a{opacity:1;transform:none;transition:opacity .42s cubic-bezier(.2,.8,.2,1) calc(.06s + var(--i)*.05s),transform .52s cubic-bezier(.3,1.3,.5,1) calc(.06s + var(--i)*.05s)}
.mnu-cta{display:flex;align-items:center;justify-content:center;gap:10px;height:56px;border-radius:28px;background:#fff;color:#0b0b0c !important;font-size:17px;font-weight:600;letter-spacing:-.01em}
.mnu-cta svg{width:17px;height:17px;color:#FF5A1F}
.mnu-cta:active{transform:scale(.98)}
@media (prefers-reduced-motion:reduce){.mnu,.mnu *{transition:none !important}}
`;
