import { useCallback, useEffect, useRef, useState } from "react";
import VeyaHero from "./components/VeyaHero";
import Intro from "./components/Intro";
import { BRAND, DOWNLOAD_HREF, SECTIONS } from "./site";
import { MenuButton, MenuSheet } from "./components/Menu";
import { MoreSections, OneScreen } from "./catena";

/** The bar that slides in once the hero has scrolled away: the wordmark, the sections, the download pill. */
function StickyBar({ shown, onMenu }: { shown: boolean; onMenu: () => void }) {
  return (
    <header className="bar" data-shown={shown} aria-hidden={!shown}>
      <div className="bar-in">
        <a className="bar-brand" href="#top" tabIndex={shown ? 0 : -1}>
          {BRAND}
        </a>
        <nav className="bar-links" aria-label="Sections">
          {SECTIONS.map(([label, to]) => (
            <a key={to} href={to} tabIndex={shown ? 0 : -1}>
              {label}
            </a>
          ))}
        </nav>
        <a className="pill pill-sm" href={DOWNLOAD_HREF} tabIndex={shown ? 0 : -1}>
          Download
        </a>
        <MenuButton className="bar-menu" onOpen={onMenu} tabIndex={shown ? 0 : -1} />
      </div>
    </header>
  );
}

export default function App() {
  const hero = useRef<HTMLDivElement>(null);
  const [past, setPast] = useState(false);
  const [menu, setMenu] = useState(false);
  const openMenu = useCallback(() => setMenu(true), []);
  const closeMenu = useCallback(() => setMenu(false), []);
  useEffect(() => {
    const el = hero.current;
    if (!el) return;
    const io = new IntersectionObserver(([e]) => setPast(!e.isIntersecting && e.boundingClientRect.top < 0), { threshold: 0.04 });
    io.observe(el);
    return () => io.disconnect();
  }, []);

  return (
    <>
      <Intro />
      <StickyBar shown={past} onMenu={openMenu} />
      <div id="top" ref={hero}>
        <VeyaHero href={DOWNLOAD_HREF} onMenu={openMenu} />
      </div>
      <main>
        <OneScreen href={DOWNLOAD_HREF} />
        <MoreSections href={DOWNLOAD_HREF} brand={BRAND} />
      </main>
      <MenuSheet open={menu} onClose={closeMenu} href={DOWNLOAD_HREF} />
    </>
  );
}
