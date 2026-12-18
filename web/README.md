# Veya Money · website

The landing page for Veya Money: one page, Vite + React + TypeScript, no other dependencies.

```sh
cd web
npm install
npm run dev        # http://localhost:5173
npm run build      # typechecks, then writes dist/ (a static site: host it anywhere)
npm run typecheck
```

## What's where

| File | What it is |
|---|---|
| `src/components/VeyaHero.tsx` | The first screen: Construct Design's Catena hero in the splash's style. A glass chain in the app's tints, raymarched in WebGL over the glyph smoke, a glare travelling link to link. Its pictures in `public/design/websites/catena/` (the still before WebGL draws, and the pair the close uses) are renders of this same shader. Its motion is tuned by hand: leave the physics |
| `src/components/Menu.tsx` | The menu where the links don't fit (the hero on a phone, the following bar under 1080 px): a round two-line button and a full-screen sheet with the sections from `SECTIONS` in `site.ts` |
| `src/legal/Legal.tsx` | The legal pages, at `/legal/privacy`, `/legal/terms`, `/legal/disclaimer` (not financial advice) and `/legal/help`: one layout, the text of each page next to it. Every line is what the app does today; keep them in step with the app. `main.tsx` picks the page from the path; the `_redirects` the build writes (`vite.config.ts`) serves them on Netlify. |
| `src/components/LoggerScreen.tsx` | The app's real Home (the Logger tab) scrolled down to every payment, ported from `LoggerHomeView` (top bar, filters), `TxnRow`/`TxnIcon` (rows) and the floating tab bar: laid out in the app's points on a 393-wide screen and scaled to the phone. The avatar is the app's memoji (`src/assets/memoji.webp`, imported so Vite bundles it) |
| `src/components/WrenDrop.tsx` | Wren's drop of black ferrofluid, ported from the app's `WrenKit.swift` (canvas 2D, same physics). In the hero's Wren corner it plays the app's loop on its own: listens, works, writes, settles. Pauses off screen; still under reduced motion |
| `src/components/GlyphSmoke.tsx` | The splash screen's background, ported from `client/Sources/VeyaMoney/Design/GlyphSmoke.swift` |
| `src/components/DotAmount.tsx` | The splash screen's dot board, ported from `client/Sources/VeyaMoney/Design/DotAmount.swift` |
| `src/catena.tsx` | The page under the hero, from Construct Design's Catena: /01 the app's real Home on a phone, scrolled to every payment (see `LoggerScreen.tsx`), with the four ways a payment comes in strung on one line that runs into it (a pulse from the card a payment came through to the phone; on a phone the line is measured from the stacked cards), /02 four things the app does besides logging (the Groups tab; the Plan tab's money plan, investment plan and goals) as pebbles, /03 three promises as glowing blocks (the three things people ask an expense tracker about: a bank login, reading their messages, their data sold), /04 the Plan tab in detail (the ten money plans, the pots, goals, where savings go) with a ring for the share of your pay that goes to needs, /05 Wren (its drop on the stage, with the question, the steps, the answer and its card following the drop's phases), /06 the questions people actually ask, then the close and the footer |
| `vite.config.ts` (writes `_redirects`), `public/.well-known/apple-app-site-association`, `public/_headers` | Group invite links (`/invite/CODE`): the page people without the app see is the server's (`server/src/lib/invitePage.ts`), proxied here so the link stays on this domain; the file tells iOS to open those links in the app (served as JSON). The API's address is one setting, `VEYA_API_ORIGIN` in the root `netlify.toml`: the build writes `_redirects` from it (and the legal pages' rule). If the API moves, change it there |
| `src/styles.css` | The page's ground rules and the bar that follows the hero; each section carries its own styles |
| `src/site.ts` | The App Store link. Until it's set, every download button scrolls to the download section |

Every claim on the page is something the app does today (see the root README). The figures on the boards
and tiles are illustrations of the app's screens. When a feature changes, change its copy here too.

Everything respects `prefers-reduced-motion`, and the hero recomposes for phones under 700 px wide.
