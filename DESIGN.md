# Veya Money Design

The source of truth for how Veya Money (the iOS app) looks, written from the shipped SwiftUI code. Shared tokens and components live in `client/Sources/VeyaMoney/Design/` (`Theme.swift`, `Components.swift`, `Blip.swift` and the Construct Design ports); each tab's world lives in its own kit: `Views/Plan/KneadKit.swift` (Plan, "Knead"), `Views/Logger/TillHome.swift` and `TillLedger.swift` (Logger, "Till" and "Ledger"), `Views/Groups/AlmanacKit.swift` (Groups, "Almanac"), `Views/Settings/ProfileEmber.swift` (Profile and Settings, "Ember") and `Views/AI/WrenKit.swift` (Wren, "Wren"). If the design changes, update this file and the tokens together.

## The shape of the app

Every tab is a dark world of its own, ported from one Construct Design block (Tobia Donadon) and following that block's colours, type and motion rather than a single app-wide look. The worlds share three things:

- **Type:** the system face (SF Pro) at fixed sizes, through each kit's `font(_:_:)` helper. The only bundled face is Red Hat Display ExtraBold, for money in Till.
- **Colour:** Almanac's five card tints are the app's one set of category and chart colours. Knead's kinds, Till's marbles and every chart are drawn from them.
- **Motion and feedback:** springs with a small overshoot, a press that dips to about 95%, `sensoryFeedback` haptics, and tiny synthesized sounds through `Blip`. Every world has a Reduce Motion path.

| World | Tab / screens | Screen modifier | Ground | Kit |
|---|---|---|---|---|
| Knead | Plan (goals and budget plan) | `.kneadScreen(_:chrome:)` | `Knead.ground` `#0C0C0E`, or Poured Chrome (shade 0.86) for setup forms | `KneadKit.swift` |
| Till / Ledger | Logger (spending) | `.tillScreen(_:smoke:)` | `Till.ground` `#0A0A0C`, or Glyph Smoke (white, shade 0.7) | `TillHome.swift`, `TillLedger.swift` |
| Almanac | Groups (shared expenses) | `.almanacScreen(_:)` | black with an 8pt dot grid (`Almanac.dotTile`) | `AlmanacKit.swift` |
| Ember | Profile and Settings | `.emberScreen(_:)` | pure black, one drifting cobalt glow | `ProfileEmber.swift` |
| Wren | The assistant | (Till's ground and inks) | `Till.ground` | `WrenKit.swift` |

Tab order is `Theme.tabOrder`: Plan, Logger, Groups.

Each screen modifier sets `.environment(\.colorScheme, .dark)`, an inline navigation title, a toolbar background in the world's ground (hidden over Chrome or Smoke) and `.toolbarColorScheme(.dark)`. Knead and Till also set `\.till = true`; Ember sets `\.ember = true`. Those two environment flags are how the shared components in `Components.swift` know which world they're drawing in (see Shared components).

## Shared tokens (`Design/Theme.swift`)

`Theme` predates the worlds: it was the light "Soft light + lime" sticker look. Most surface and text tokens are now `Color(light:dark:)` pairs, where the light value is the original sticker colour and the dark value is Almanac's. Under a world's dark colour scheme the dark value is used.

### Surfaces and text

| Token | Light | Dark | Use for |
|---|---|---|---|
| `Theme.bg` | `#F6F5F2` | `#000000` | Screen ground outside a world |
| `Theme.card` | `#FFFFFF` | `#141416` | Cards, sheet backgrounds (`presentationBackground`) |
| `Theme.chip` | `#EFEDE8` | `#232326` | Unselected chips |
| `Theme.segment` | `#EAE8E2` | `#1A1A1D` | Segment tracks |
| `Theme.track` | `#E7E5DF` | `#2A2A2E` | Empty progress tracks |
| `Theme.border` | `#E2E0DA` | `#2C2C30` | Borders |
| `Theme.line` | `#EEF0F3` | `#26262A` | Row dividers |
| `Theme.input` | `#F6F5F2` | `#1C1C1F` | Text field fill |
| `Theme.ink` | `#111317` | `#F5F5F7` | Primary text and ink fills |
| `Theme.onInk` | `#FFFFFF` | `#0A0A0C` | Type on an ink-filled button |
| `Theme.outlineColor` | `#111317` | white at 14% | Sticker outline / dark hairline |
| `Theme.highlight` / `onHighlight` | `#C8F169` / `#111317` | `#FFFFFF` / `#0A0A0C` | What's on or chosen, and the ink on it |
| `Theme.toggleOn` | `#111317` | `#2F6BFF` | An on switch (blue in dark so the white knob shows) |
| `Theme.softLine` | `#D5D8DE` | `#34343A` | Unselected chip outline |
| `Theme.body` | `#4B505A` | `#C4C4CC` | Body copy |
| `Theme.subtle` | `#626873` | `#9A9AA2` | Secondary text |
| `Theme.muted` | `#6B6A66` | `#8A8A90` | Tertiary text |

### Accent and status

| Token | Value | Use for |
|---|---|---|
| `Theme.lime` / `limeInk` | `#C8F169` / `#1F2A0A` | The light look's accent and the ink on it |
| `Theme.olive` | `#3F6212` | Lime-family text |
| `Theme.goalBar` | `#9BD13A` | Goal progress bars |
| `Theme.green` | `#15803D` (dark `#4ADE80`) | Good direction |
| `Theme.red` | `#B42318` (dark `#FF6B6B`) | Bad direction, over budget |
| `Theme.warn` | `#9A4A00` (dark `#FFB547`) | Warnings |
| `Theme.amber` / `obYellow` | `#FFB547` | Amber state, onboarding yellow |
| `Theme.danger` | `#FF5A5A` | Destructive |
| `Theme.tabIdle` | `#B4B9C2` | Idle tab icons, disabled light button |
| `Theme.loggerHeader` / `planHeader` / `groupsHeaderOwed` | `#6FA3FF` / `#B9A1FF` / `#3DDC97` | Home tab headers (shared with onboarding) |
| `Theme.chartPalette` / `chartPaletteAlt` | `ChartTone.series` / `.seriesAlt` | Chart series (see Almanac) |

`Theme.personPalette` holds six soft avatar swatches (`Swatch(bg:fg:)`): peach `#FFE2B8`/`#7A4300`, mint `#D7F7E8`/`#0B5A37`, blue `#DCE6FF`/`#1E3A8A`, lilac `#EDE5FF`/`#4B2A99`, rose `#FFDCDC`/`#8A1C1C`, butter `#FFF4B8`/`#5C4A00`. `settledSwatch`, `owedSwatch` and `subSwatch` reuse mint, rose and lilac.

`Theme.sourceColor(_:)` colours the dot that says where a payment was captured: HDFC SMS `#2F6BFF`, ICICI SMS `#6FA3FF`, Card `#111317`, Screenshot (older rows) `#3DDC97`, Bill scan `#FFB547`, Group `#FFC94D`, any UPI app `#7C5CFF`, anything else `#B4B9C2`.

`Theme.outline` is `2` (pt): the sticker outline width in the light look.

### Colour helpers

- `Color(hex:opacity:)` for fixed colours; `Color(light:dark:lightOpacity:darkOpacity:)` for a pair that follows the colour scheme.
- `Almanac.mix(_:to:_:)` and `Till.mix(_:to:_:_:)` mix a hex towards white (`to: 1`) or black (`to: 0`) by `k`, like CSS `color-mix`. Use them for lit tops and deep bottoms rather than inventing new hexes.

## Typography

All on-screen text is the **system face** (SF Pro), set through a world's helper so each world keeps its own fixed sizes:

| Helper | Weights it maps to | Default weight | World |
|---|---|---|---|
| `Knead.font(_:_:)` (and `Knead.uiFont` for measuring) | Regular, Medium, Semibold, Bold | Regular | Plan |
| `Almanac.font(_:_:)` | Medium, Semibold, Bold | Semibold | Groups |
| `Font.ember(_:_:)` | as given | Medium | Profile, Settings |
| `Wren.font(_:_:)` | as given | Medium | Wren |
| `.system(size:weight:)` directly | as given | | Till and shared components |
| `Till.money(_:)` | Red Hat Display ExtraBold | | Money figures in Till |

The helpers collapse heavier weights to Bold and lighter ones to Regular or Medium, so a world can't drift into Heavy, Black, Light or Thin.

Sizes in use, by world (all pt):

- **Knead:** 23 semibold (set-plan headline), 18 semibold (pot title), 15 semibold (₹), 14.5 semibold, 13.5 / 13 regular, 12.5 medium, 12 medium. Pot amounts scale with the pot (`s * 0.42`).
- **Almanac:** 44 bold (dial value), 13.5 medium, 12 medium. Balances are written in **dot digits** (`AlmanacDots`, a 6×9 round-dot matrix per glyph) via `Almanac.dots(_:hidden:)`: `+2400`, `-12k`, `+1.2L`, `---` when hidden.
- **Till:** money in `Till.money` (16 in rows, larger in the tank head); labels 15 / 13 semibold-medium, keys 11.5 medium-semibold.
- **Ember:** 16.5 / 16 for row labels, 15 semibold for values, 14 semibold chips, 13 section labels and notes.
- **Shared components:** primary button 16 semibold (17 in Till), chip 13 semibold (13.5 in Till, 14 in Ember), section label 12 semibold (13 medium in Till and Ember), info rows 15.

### Fonts

- **SF Pro** is the system face; nothing to bundle.
- **Red Hat Display ExtraBold** is bundled at `client/Sources/VeyaMoney/Resources/Fonts/RedHatDisplay-ExtraBold.ttf` (SIL OFL, licence beside it), registered in `Info.plist` and `project.yml` under `UIAppFonts`, and loaded by PostScript name `"RedHatDisplay-ExtraBold"`.
- **Parkinsans is not bundled.** No font file, `UIAppFonts` entry or `.custom("Parkinsans…")` call exists in the source as of this writing. If it's added, register it in both `Info.plist` and `project.yml`, give it a helper in the kit that owns it, and add a row to this table.

### Rules

- Use a world's helper or the sizes listed above; don't add new faces or weights without adding them here.
- Money uses tabular digits or a dot/roll display (`KneadRoll`, `AlmanacDots`, `DotAmount`, `DotDigits`) so changing numbers don't jitter.

## Knead (Plan tab)

`Views/Plan/KneadKit.swift`. The month's plan as dough: each category is a soft pot made of round lobes that you feed, thin, drag into the plan and set.

### Colour

| Token | Value | Use for |
|---|---|---|
| `Knead.ground` | `#0C0C0E` | Screen and toolbar ground |
| `Knead.paper` | `#F4F4F1` | Type and marks on the ground and on the kinds (`Knead.onKind`) |
| `Knead.dim` | `#8D8D95` | Secondary text |
| `Knead.over` | `#FF6A55` | Over the income |
| `Knead.kind(0)` needs | `#7C1450` (Almanac plum) | Needs |
| `Knead.kind(1)` wants | `#1740FF` (Almanac cobalt) | Wants |
| `Knead.kind(2)` later | `#16868A` (Almanac teal) | Later / savings |

Kinds are never filled flat: `Knead.kindStops(_:)` lights them like the Groups cards, mixed 14% to white at the top, the colour at 55%, 10% to black at the bottom. Use `kindFill(_:)` for shapes and `kindShading(_:in:)` inside a `Canvas`.

### Shape

- Pots are clusters of circles from `Knead.shapes` (eight lobe sets, from four lobes to two) fused with a seam of 1.3; the row is 134pt tall (`rowHeight`).
- Feeding steps by amount (`Knead.step`): ₹100 under ₹3,000, ₹250 under ₹8,000, ₹500 under ₹20,000, ₹1,000 above.

### Motion

| Token | Curve | Use for |
|---|---|---|
| `Knead.spring` | `.spring(response: 0.55, dampingFraction: 0.58)` | Releases, presses springing back |
| `Knead.ease(_:)` | `.timingCurve(0.3, 1.45, 0.5, 1, duration:)`: overshoots, then lands | Arrivals (0.4, 0.45, 0.6 s) |
| exits | `.easeOut(duration: 0.15)` | Things leaving or unsetting |
| `KneadPress` | scale 0.95; `.easeOut(0.1)` down, `Knead.spring` back | Buttons |

### Feedback

Haptics on `KneadBoard`: light impact (0.7) when pots fuse, medium on pickup, selection on each step, light on a thud (drop), success when the plan is set, error when it can't be (over income or empty).

Sounds (`Blip`, sine unless noted, `f`→`to` Hz over `d` s):

| Moment | Tone |
|---|---|
| Pick up while set | 300→180, 0.05 |
| Carry over a new spot | 520→740, 0.03 |
| Drop in | 250→150, 0.05 |
| Take out | 420→240, 0.05 |
| Hop | 440→660, 0.045 |
| Select / deselect | 620, 0.025, triangle |
| Feed / thin | triangle at 760 + fullness × 900 (+120 when feeding), 0.02 |
| Edit a set plan | 520→380, 0.04 |
| Can't set | 150, 0.06, square |
| Set | C5–E5–G5–C6 arpeggio (523, 659, 784, 1046) at 0 / 0.08 / 0.16 / 0.25 s |

Setting the plan says so in its own bubble: no toast on top.

**Reduce Motion:** the board model is configured with `reduced`; pots don't breathe (`breathe = 0`), idle hops stop and moves settle in one step (`k = 1`).

## Till and Ledger (Logger tab)

`Views/Logger/TillHome.swift`, `TillLedger.swift`. This month's spending as a glass tank of marbles, one per payment and sized by what it cost, over Ledger's line chart you scrub with a finger.

### Colour

| Token | Value | Use for |
|---|---|---|
| `Till.tone` / `toneColor` | `#2F6BFF` | The big marbles, the handle, the plan line, the live dot |
| `Till.ground` | `#0A0A0C` | Screen and toolbar ground; type on white pieces |
| `Till.lift` | `#17171C` | Raised surfaces |
| `Till.ink` | `#F5F5F7` | Primary text; selected chip and button fill |
| `Till.ink2` | `#8F9099` | Secondary text, unselected segment labels |
| `Till.ink3` | `#5A5B63` | Tertiary text |
| `Till.key` | `#C9CAD2` | The marble key |
| `Till.good` / `Till.bad` | `#7FD6A2` / `#FF5C4D` | Semantic only: good and bad direction |
| `Till.tile` | white at 5.5% | Tiles, cards, unselected chips |
| `Till.chart` | `ChartTone.series` | Chart series |

Marbles come in five bands (`Till.bandFloors`: under ₹200, ₹200+, ₹500+, ₹2,000+, ₹5,000+) with radii 5.2 / 6.9 / 8.7 / 10.7 / 12.8 pt before the tank scales them, in Almanac's tints cool to hot: teal, blue, plum, orange, pink (`Till.marbleColors`).

### The Till style for shared pieces

With `\.till` set, shared components drop the sticker outline for a **0.5pt white hairline at 7–8%**, fill with `Till.tile`, and use white (`Till.ink`) for "chosen". Line icons, no fills. Cards in this style use radius 20 (`FormCard`) or 22 (`WhiteCard`, `EmptyState`, `DetailHero`).

### Motion

| Token | Curve | Use for |
|---|---|---|
| `Till.spring` | `.spring(response: 0.5, dampingFraction: 0.62)` | Presses (`TillPress`, scale 0.95), sends, swipes back |
| Ledger range switch | `.spring(response: 0.38, dampingFraction: 0.8)` | Range pills |
| Ledger morph | `.spring(response: 0.52, dampingFraction: 0.78)` | One line morphing into the next (`LedgerVector` is animatable) |
| Scrub release | `.spring(response: 0.4, dampingFraction: 0.8)` | The head leaving |
| Amount roll | `.spring(response: 0.8, dampingFraction: 0.72)` | Changing totals |

### Feedback

- Haptics: light impact (0.7) when a marble lands, rigid impact (0.35) when marbles clack, selection on each notch and range change, success when a payment is sent.
- Sounds: scrubbing the Ledger ticks every point you cross, a triangle at 380 + height × 900 Hz (0.028 s), so you hear the month go up. Lens/range taps play 520 Hz (0.03 s).

**Reduce Motion:** the tank's physics settles in one step (`e = 1`), swipes and morphs use `.linear(duration: 0.01)`, the live point is drawn still, and Glyph Smoke pauses its timeline (a touch still pokes it).

## Almanac (Groups tab)

`Views/Groups/AlmanacKit.swift`. Five tall colour cards lying over each other on a black dotted ground, each with a dark pool in its middle, a bold name in its corner and one drawing. Tap one and it opens on a spring while the others tuck.

### Colour

| Token | Card | Hex | Pool (deep centre) | Use for |
|---|---|---|---|---|
| `Almanac.tints[0]` | Air | `#E0185C` | `rgb(22,2,10)` at 92% | `ChartTone.pink`, `ChartTone.down` |
| `Almanac.tints[1]` | Moon | `#16868A` | `rgb(4,12,14)` at 94% | `ChartTone.teal`, `ChartTone.up`, Knead "later" |
| `Almanac.tints[2]` | Tide | `#FF5A1F` | `rgb(26,6,0)` at 90% | `ChartTone.orange` |
| `Almanac.tints[3]` | Daylight | `#7C1450` | `rgb(12,2,10)` at 92% | `ChartTone.plum`, `ChartTone.over`, Knead "needs" |
| `Almanac.tints[4]` | Wind | `#1740FF` | `rgb(2,6,40)` at 86% | `ChartTone.blue`, Knead "wants" |

- `Almanac.accent` is white: the pill, the tide loops, the dial's ticks.
- Ground: black with a `#303034` dot, 1.6pt every 8pt (`AlmanacGround`). A sheet of film grain (`Almanac.grain`) lies over the card stack.
- Group covers are **wet paint** (`WetPaint`, a Metal mesh gradient) in four paints, deep / main / light / bright, with a black 14%→38% shade so white type reads:

  | Name | Paints |
  |---|---|
  | Lagoon | `#06323A` `#19B6A2` `#E9F27C` `#FF7F5C` |
  | Ember | `#1C1014` `#D8321F` `#FFB347` `#F6E7D2` |
  | Sky | `#0A1A3C` `#2F6BFF` `#BFE6FF` `#F4F7FB` |
  | Meadow | `#10231A` `#2F8F5B` `#CFE86B` `#F3EFE2` |

  Where a group needs one colour (bars, dots), `Almanac.tint(group:)` uses its main paint with the deep paint as the pool.

### Charts (`ChartTone`)

Every chart in the app draws in these five tints, **flat**: no gradient, no outline. Line charts keep Ledger's look. `ChartTone.series` is blue, teal, orange, pink, plum; `seriesAlt` (category charts, so they don't echo member charts) is teal, orange, pink, plum, blue. `ChartTone.overText` is plum mixed 45% to white, for text on "over".

### Shape

- Cards: `Almanac.radius` **30**, continuous corners.
- `AlmanacSurface`: tint mixed 12% to white at the top, the tint at 26%, 28% to black at the bottom; an elliptical pool centred at y 190; a 1pt edge going from white 28% at the top to 6%; and a 64pt gradient shadow thrown **up** onto the card above (not a blur: a blurred shadow on five moving cards cost most of every frame). An open card loses its pool and shadow (0.35 s / 0.25 s ease-out). The Wind card's pool sits higher and wider.

### Motion

| Token | Curve | Use for |
|---|---|---|
| `Almanac.spring` | `.spring(response: 0.5, dampingFraction: 0.68)` (the original's 640 ms spring) | Cards opening and tucking |
| `Almanac.out` | `.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42)` | Things that leave |
| Dot digits | `.spring(response: 0.42, dampingFraction: 0.6)`, staggered | A new value relighting in a wave from the top left |
| Dial | `.spring(response: 0.56, dampingFraction: 0.7)` delayed 0.1 in; `.easeOut(0.16)` out | The balance dial |
| `AlmanacPress` | scale 0.95; `.easeOut(0.09)` down, `.spring(0.38, 0.6)` back | Buttons |
| `AlmanacPill` | `.spring(response: 0.46, dampingFraction: 0.62)` | Hold-to-act pill |

### Feedback

Almanac has **no sounds**; haptics stand in. `AlmanacPress` gives a light impact (0.7) on press; `AlmanacPill` a medium impact on hold and a light one (0.6) on release.

**Reduce Motion (`calm`):** dot digits and the pill change with no animation, the pill's level meter jumps to its target, and its loop holds still.

## Ember (Profile and Settings)

`Views/Settings/ProfileEmber.swift`. Pure black with one point of light: a cobalt glow that drifts, with the Wallet widget floating over its corner.

### Colour

| Token | Value | Use for |
|---|---|---|
| `Ember.tone` / `toneColor` | `#2F6BFF` | The glow; everything in the panel is mixed from it; selected chips |
| `Ember.tile` | `#141414` | The two big tiles, form cards (pressed `#1B1B1B`) |
| `Ember.well` | `#171717` | Rows' wells (pressed `#222222`) |
| `Ember.dim` | `#8A8A8A` | Secondary text |
| `Ember.note` | `#6F6F6F` | Notes |
| `Ember.paleInk` | `#17110B` | Text on the pale corner of the panel |
| `Ember.accent` | `#7EA6FF` | The glow lifted for text on black |
| `Ember.danger` / `Ember.good` | `#FF6B6B` / `#30D158` | States |

Unselected chips in Ember are `#1F1F1F` with white type; no outlines.

### Shape

Big tiles radius **42**, rows radius **17**, form cards radius **26** (padding 20 × 4), chips 38pt tall.

### Motion

| Token | Curve | Use for |
|---|---|---|
| `Ember.spring` | `.spring(response: 0.45, dampingFraction: 0.62)` | Tiles, rows, notes, phase changes |
| `EmberPress` | scale 0.955, brightness +0.03; `.easeOut(0.1)` down, `.spring(0.42, 0.6)` back | Buttons |
| `EmberTileStyle` | dips to 95.5% and darkens | The two big tiles |
| Tilt | `.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42)` | The wallet tilting under a finger and settling |

### Feedback

Sounds (`Ember.Sound`, each rising in 3 ms):

- `tile(up:)`: a low triangle tap 180→120, then a sweep up (520→1180) or down (940→460).
- `row()`: triangle 420→300.
- `ring(closed:)`: 880 Hz when pressed; two notes, 1320 and 1760, when it closes.

Haptics: light impact on each flight and when the ring starts loading.

**Reduce Motion:** the glow doesn't float, the wallet doesn't tilt, and staged delays drop (260 ms → 0, 650 ms → 50 ms).

## Wren, the assistant

`Views/AI/WrenKit.swift`. The assistant as something you watch at work: a drop of black ferrofluid that listens, works, writes and settles; under it what you said, the steps as they tick off, and an answer that types itself out and becomes a card you can keep. The motion is the design's own, tuned by hand: leave the physics.

### Colour

Wren sits on Till's ground and inks so it matches the other tabs.

| Token | Value | Use for |
|---|---|---|
| `Wren.ink` / `ink2` / `ink3` | `Till.ink` / `ink2` / `ink3` | Text |
| `Wren.paper` | `Till.ground` | Text on the white pieces (pill, Keep, tile, badge) |
| `Wren.accent` | `Till.toneColor` `#2F6BFF` | The one live colour: waveform ring, bounce light, running step, caret, pill while listening |
| `Wren.line` | white at 8% | Hairlines |
| `Wren.tile` | `Till.tile` | Answer card, second button, suggestions |
| `Wren.button` | white at 8% | Quiet buttons |

### Motion

| Token | Curve | Use for |
|---|---|---|
| `Wren.spring(_:)` | `.timingCurve(0.3, 1.4, 0.5, 1, duration:)` | Presses, swaps, arrivals land with a little overshoot |
| `Wren.word` | `.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.32)` | Each word of the answer blurring in |
| `WrenPress` | scale 0.94 on `Wren.spring(0.3)` | Buttons |

### Feedback

Sounds through `Blip`: 520→880 when you hold and it starts listening, 300→220 when a hold is let go or cancelled, 880 then 660 when the request is sent, a 2100 Hz noise click as each step ticks, 784 then 1175 when the answer is finished, 300→620 then 1480 when Keep flies the card into the tray, 420→200 when the card is dismissed, 420→240 on Stop, and a 1500 Hz noise click for New chat. Wren declares no haptics of its own.

**Reduce Motion:** the drop's clock stops, its envelope holds at 0.7, eased values jump to their targets, and the whole answer shows at once.

### Wren on an insight (`Views/AI/AskWren.swift`)

Every insight card ends with a row: `WrenMark` (the drop, 26pt and still), one line at 13.5 medium, "Ask Wren" at 12 semibold in `Till.ink2`, and the arrow. `FormCard(title:wren:)` puts it inside the card after a divider; `AskWrenCard` gives it a tile for a pair of cards or a whole section. The line says something the card doesn't (what to do, what a number means), never repeats it, and never names a product to buy. One per card, one per section in group insights.

## The Money Edit (`Views/Magazine/MagazineView.swift`)

The weekly magazine, in Ember: black, `Ember.tile` cards, the system face. Pages swipe: the cover, a page a story, the sources. `MagazineArt` is the only colour: the story's kind as Ember's glow from the top right under the grain (spending `Ember.toneColor`, saving and investing `#1FA971`, a fact `#D9822B`), darkened at the bottom where the headline sits. "For you" lines are `Ember.accent`.

## Shared components (`Design/Components.swift`)

Each shared piece reads `\.till` and `\.ember` and draws in the world it's in. Without either flag it draws the light sticker look.

| Component | Light (sticker) | Till | Ember |
|---|---|---|---|
| `PrimaryButton` | Capsule, `Theme.ink` fill (`tabIdle` disabled), 2pt outline, 16 semibold, min height 54 | `Till.ink` fill, `Till.ground` type, no outline, 17 semibold, min height 56, 35% when disabled | (as light, dark values) |
| `ChipButton` | 34pt capsule, `Theme.chip` / `Theme.ink` selected, 1.5pt outline | 36pt, `Till.tile` / `Till.ink` selected, 0.5pt white 8% hairline | 38pt, `#1F1F1F` / `Ember.toneColor` selected, no outline |
| `FormCard` | radius 20, `Theme.card`, 2pt outline | radius 20, `Till.tile`, 0.5pt white 7% | radius 26, `Ember.tile`, no outline |
| `.sticker(_:)` | `Theme.outlineColor` at `Theme.outline` (2pt) | 0.5pt white at 8% | |
| `SegmentedPills` | Every subtab, in every world: a `Till.ink` thumb sliding (`matchedGeometryEffect`) on a black track under `Till.tile`, with a 0.5pt white 7% hairline | | |
| `InputRow` | radius 12, `Theme.card`, 1.5pt outline | | |

The sticker rule from the light look still holds in its own code: **flat, no shadows**. The worlds bring their own depth (Almanac's thrown-up gradient, Ember's glow, Wallet's glass); never add a drop shadow to a shared piece.

Sheets fit their content (`.fitsSheetToContent()`): detent at the content's height, solid `Theme.card` background (shorter sheets go see-through on newer iOS otherwise), no extra bottom inset on iOS 26.

### Wallet widget (`Design/WalletWidget.swift`)

Construct Design's wallet-widget: a square of dark glass (drawn on a 276pt square and scaled to `side`), two cards standing behind a black sheet that shows the balance in dots. Tap or drag the sheet down and the cards rise and fan out; past halfway it stays open.

- Glass: radius 54, gradient `#45484E` → `#25272B` (30%) → `#16171A` (62%) → `#1D1F23`. Sheet: radius 41, `#08090A`. Cards: radius 28, `#1B1C1F` → `#111214` → `#0B0C0D`. Caption `#8B8D92`; rise note `#C9F5A3`.
- Motion: opening on `.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.56)`, a card climbing over on `.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.23)`, fades on `.timingCurve(0.25, 0.1, 0.25, 1)` at 0.2–0.4 s. Leave the timings.
- Haptics: light impact on open and on a card coming to the front.
- Reduce Motion: everything changes place at once (every animation is `nil`).

### Other Construct ports in `Design/`

Each is a hand-tuned port; keep its timings and physics. `CardFan`, `DotAmount`, `DotDigits`, `FloatTiles`, `FlowCanvas`, `FoldStack`, `GlyphSmoke` (Till's smoke backdrop, 15 fps, paused under Reduce Motion), `HeatField`, `OpenStrings`, `PileUp`, `RadarMorph`, `ReceiptPrinter`, `StretchSwitch`, `Toasts` (the app's one toast, Construct's inline-alert), `WetPaint` and `PouredChrome` (Metal shaders in `Design/Shaders/`), `Tween` (one number on a cubic-bezier, overshoot allowed).

### Tab landing (`Design/TabLanding.swift`)

`.tabLanding(_ order:rise:)`: when a tab's home comes on screen, its parts arrive top to bottom. Each rises 28pt, grows from 97% and fades in on `.spring(duration: 0.6, bounce: 0)`, 70 ms after the one before (40 ms lead). It plays on landing, not on coming back. Reduce Motion: a plain `.easeOut(0.3)` fade, 50 ms apart.

## Motion, sound and haptics: the rules

- **Curves come from the world.** Use the kit's token (`Knead.spring`, `Knead.ease`, `Till.spring`, `Almanac.spring`, `Almanac.out`, `Ember.spring`, `Wren.spring`, `Wren.word`). The house shape is a fast curve with a small overshoot, `cubic-bezier(.3, 1.4, .5, 1)`, and a decisive exit, `(.2, .8, .2, 1)`.
- **Presses dip and spring back:** 0.94–0.955 scale, a fast ease-out going down (0.09–0.1 s) and the world's spring coming back.
- **Exits are quicker than arrivals:** 0.12–0.2 s ease-out out, 0.3–0.6 s overshoot in.
- **Every animated piece reads `accessibilityReduceMotion`.** Physics and loops jump to their resting state or hold still; morphs and swipes become `.linear(duration: 0.01)` or `nil`; landings become plain fades. Touch still works.
- **Haptics through `sensoryFeedback`**, not `UIFeedbackGenerator`: light impact for presses and landings, medium for picking something up, selection for steps and notches, success when something is committed, error when it can't be.

### Blip (`Design/Blip.swift`)

`Blip.shared.play(_ tones: [Blip.Tone], attack:)` synthesizes the designs' tiny sounds (≤ 60 ms each) the way the browser originals do. A `Tone` has a pitch `f`, an optional exponential glide `to`, duration `d` (default 0.04), gain `g` (default 0.04), a `wave` (`.sine`, `.triangle`, `.square`), a start offset `at`, and `noise: true` for a band-passed click instead. Default attack is 4 ms (Ember uses 3 ms). It runs on an `AVAudioEngine` with four player nodes in the `.ambient` category with `.mixWithOthers`, so the silent switch mutes it and other audio keeps playing.

Used by Knead, Ledger, Ember, Wren and the Wallet widget (`sound` flag). Almanac and Till's tank use haptics only.

## Build rules (Swift 6)

Lessons this codebase paid for:

- **Animatable views need `nonisolated var animatableData`.** SwiftUI reads it off the main actor; a main-actor-isolated property fails strict concurrency checking (see `Views/Settings/StatsHalo.swift`).
- **A hand-written `==` on a View needs `nonisolated static func ==`.** `Equatable` conformance is called from nonisolated contexts (see `CardFace` in `Views/Plan/AuraDeck.swift`).
- **Break long numeric and animation expressions into typed `let`s.** Chained arithmetic over `Double`/`CGFloat` literals inside a modifier can exceed the type checker's time limit; give the pieces types (`let a: Double = reduceMotion ? 0 : 1`, `let morph: Animation = …`) and combine them.
- **The simulator has no camera.** Anything that scans (`ScanScreen`) must handle there being no camera and offer the photo picker instead; never assume a capture device exists.
