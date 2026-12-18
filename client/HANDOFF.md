# Veya Money: handoff for the next session

Last updated: 2 Dec 2026 (sections 0 and 2; the rest is from 15 Nov). Read this before touching the code. It covers what the app is, how it's built, every rule the owner has set, what was just done, and what's still open.

---

## TestFlight round (15 Dec 2026): what changed, and where older notes below are out of date

- **Bank SMS is the only way payments log themselves.** Alert emails, the screenshot share action and their switches,
  guides and intents are gone (`CaptureLog.Channel` and `AutoLogState.Way` have SMS only). A photo or a pasted alert still
  fills in a form by hand. `LogBankAlertIntent` keeps `fromEmail` only to turn away automations people still have.
- **Opening** (`App/LaunchOpening.swift`, `Design/Shaders/Opening.metal`): the website's intro, its shaders ported line by
  line from `web/src/components/Intro.tsx` with the same points, clock and chain. 3.65 s on every cold launch, a tap skips
  it. Change the website's and this one together. Still the app's plain first screen with Reduce Motion or without Metal.
- **Face ID** asks every time the app comes back, with no 30-second grace.
- **Pocket and Home open on the phone's saved copy** and then load from the server (`SyncEngine.start`). `loaded` and
  `lostConnection` say which; a lost connection shows a "No internet" toast.
- **One payment, two SMS**: `Store/AlertPrints.swift` (reference, wording, biller's thank-you) and `LoggerStore.duplicate`.
  Card bills, transfers and wallet loads are left to `pairOtherSide`.
- **Card bills**: `AlertParser.billerWords` keeps electricity, phone and the rest from reading as one; a credit on a credit
  card with no shop named is a card bill. They stay out of spending.
- **Photos** go through `Store/PhotoIntake.swift` (made smaller off the main thread) before anything reads them.
- **People** (`Views/Groups/PeopleView.swift`, `GET /v1/people`): everyone with the app you've shared a group with, each
  once. `Person.accountID` is their account. Someone with one is added to a new group straight away. Anyone else is added
  by name (`Store/GroupPeople.swift`, `AddByNameField`): a full member with no account, shown only in that group until
  they get the app and join. A name never matches a person to their place; the link does.
- **Joining is per group**: a group link joins its group, a personal link joins one person's place in one group, and
  neither joins anything else. `AppStore.notJoinedIn` (from the member rows, on load) says whose place in a group is
  still unjoined, so the same person can be in one group and only a name in another; ask `hasJoined(_:in:)`.
- **App sounds** is one switch (`AppSettings.appSounds`), checked in `Blip`.
- **Wren on every insight**: `FormCard(title:wren:)` or `AskWrenCard`, given a `WrenTopic` (the line, the question, the
  card's figures in words). Figures use `inrShown`, the line uses `inr`. A new insight card needs one. A tap opens Wren
  asking about that card (`.askWren`); the server gets the figures as `about`, and offline Wren says it only has the card.
- **The Money Edit** (`Store/MoneyMagazine.swift`, `Views/Magazine/MagazineView.swift`, server `src/services/magazine.ts`):
  one issue a week, kept on the phone; the newspaper on Profile shows once there is one. "For you" is worked out here from
  the topics; `TOPICS` on the server and `magazineReason(topic:)` go together.
- Tests for all of this: `Tests/VeyaMoneyTests/TestFlightTests.swift`.

## Shared groups and the month change (15 Dec 2026): read before editing sync

- **Person ids are private to a phone.** "me" is whoever holds it, and contacts have their own ids on each phone.
  Anything in a shared row (group, expense) that names a person goes out with `who` (that id → the member row) and
  is read back through `Sync/SharedPeople.swift`. Payers and splits use member rows and are the truth about who
  paid. Never read a person id straight out of a group's `extra`.
- **"Paid" is only true of one month.** Bills, EMIs, incomes, skipped entries, savings, subscriptions and the cash a
  month started with sync with `forMonth`, and `Store/MonthRoll.swift` starts them over on the first load of a new
  month. A new "this month" flag on a synced record needs a line there. The server's 9 am reminders read it too.
- Un-ticking a bill or EMI, or removing an EMI, only takes back this month's payment.

## Performance (2 Dec 2026, evening): read before editing the store or sync

- `Design/Formatters.swift`: number and date formatters made once. `store.inr` and the month names use it; use it
  instead of making a `NumberFormatter`/`DateFormatter` in a view or the store.
- `Store/DerivedCache.swift`: `spendEntries`, `nets` and `debts` are kept until their inputs change. **If
  `isCounted`, `accountCounts`, `nets` or `debts` start reading another store property, add it to
  `readSpendInputs` / `readGroupInputs` there**, or the kept totals go stale.
- `SyncEngine.load` refills the store with `store.refill(\.property, value)`, which only writes when the value
  differs, so coming back to the app doesn't redraw every screen and start a save. Use it for new properties too.
- My code, Stats and Pay keep only what moves inside their `TimelineView`; the still parts are laid out once,
  under and over it in the same order. Keep new still pieces outside the timeline.
- A save keeps its records snapshot (`recordSnapshot`) for the offline copy written right after; `observe()` bumps
  `storeRevision` synchronously on every change, so a stale snapshot is never reused.
- `QRCode.image(for:)` keeps each code (one Core Image context); `Txn.alertHash` is faster, and the save remembers
  each message's hash (`SyncEngine.hashOf`).

## 0. Latest (2 Dec 2026)

The repo moved to `~/Desktop/Code/Products/VeyaStudio/VeyaMoney`. The backend is connected (see `server/TODO.md` section 3 for what's wired). This session added:

- **Sign-in is Apple or Google, no phone number.** The sign-in screen has Continue with Apple and Continue with Google (`Sync/GoogleSignIn.swift`, no Google SDK); debug builds add "Use the demo account". Onboarding is name, picture, age, UPI. Edit profile has Sign in with Apple / Google rows to link the other one (`ProfileSignInRow`). Google needs `GOOGLE_CLIENT_ID` in `project.yml` (see `server/TODO.md`).
- **Shortcuts setup guides** (`Views/Settings/SetupGuide.swift`): Settings › Auto-logging opens a full-screen, one-tap-per-step guide for each automation (SMS with Rs / INR / A/c, alert emails, the share-sheet shortcut for screenshots). Each step draws the Shortcuts screen (`GuidePhone`) with the thing to tap ringed in lime and a tapping dot (a still ring with Reduce Motion), one line, and Copy for anything to type. The step is kept per guide (UserDefaults), so going to Shortcuts and back resumes; "I've done this" marks it set up (`GuideProgress`) and offers the next. Rows show Working (`CaptureLog` saw one) / Waiting / Set up. "Open Shortcuts" uses `shortcuts://` (there is no link straight to Automation; `shortcuts://create-automation` opened a blank shortcut). On iOS 27 an automation lives inside its shortcut, so a guide with a link in `SetupGuide.sharedLinks` (iCloud shortcut with "When I receive a message where Message contains Rs" → Log bank alert) is four steps: Get the shortcut → Add Shortcut → open it → › → Automation on (shared shortcuts arrive switched off). All five have links (made on the owner's iPhone, 3 Dec 2026): Veya Money · Bank SMS (Rs / INR / A/c) and Veya Money · Bank emails (Subject contains "alert", From an email on) are four steps; Log to Veya Money (share sheet, Images only) is two: add it, share a receipt to it. To change one, edit it on an iPhone, share a new iCloud link and swap it in `sharedLinks`. Before iOS 27 the build-it-yourself guide shows (its drawings are the iOS 18 layout). `LogBankAlertIntent` and `LogScreenshotIntent` have parameter summaries ("Log [Message] as a bank alert") that the drawings match: if Apple's Shortcuts layout changes, update the drawings.
- **Notifications.** The permission is asked at the end of onboarding (`OnboardingView.finish` → `Notifications.setUp(ask: true)`), not at sign-in; later launches only register if allowed (someone who finished onboarding on an older version is asked at the next launch). From the phone, only while the app isn't on screen: To review (batched), Money in, Budget (80% and over, once a month each), A payment is waiting (always), the weekly recap (Sunday 7 pm), Auto-logging stopped (per iPhone switch), and bill and EMI reminders: `Notifications.scheduleBillReminders` schedules 9 am on the due day and 3 days before for the next 40 days (redone when bills, EMIs, the switch or Hide amounts change, and on each return to the app). From the server (APNs): group activity, and the 9 am bill run, which skips phones that register with `localReminders` and opened in the last 3 weeks (`worker/push.ts remindsItself`), so nobody gets a reminder twice. Settings shows the count of the 7 switches on screen.
- **When an iOS update breaks auto-logging.** Three layers. (1) In the app: `CaptureLog.arrived` notes when each way (SMS, email, screenshot) last logged something it could read (a payment or card dues; not every SMS with "Rs", so an OTP or an empty message from a broken iOS doesn't count as working). Switched on but nothing for 7 days (SMS) or 14 (email) shows "Quiet" on Home's pill, Settings' hero and the automation rows, plus a "Bank SMS quiet since…" card in Auto-logging (Open Shortcuts to check; Set it up again opens the guide that was working). A local notification is kept one wait after the last arrival by `CaptureLog.reconcileNudges` (launch, background, switch changes, each arrival; cleared at log out; its own switch in Settings › Notifications, per iPhone). Switching a source back on by hand restarts its clock. (2) In Grafana: every request sends `X-iOS-Version` (major.minor) and `X-App-Version`; `/v1/app/config` counts opens of signed-in apps (any of our tokens, expired or not) and `POST /v1/captures` counts arrivals (rate-limited per user), as `veyamoney_app_opens_total` / `veyamoney_captures_total` by iOS major.minor. From an automation the app sends them without renewing the session (`renewing: false`: a renewal cut short by iOS suspending the app reads as a stolen token); what doesn't get through goes at the next launch. Alerts (group "Veya Money auto-logging", email): "Auto-logging quiet on one iOS version" (a version should have logged 6 or more bank SMS in a day at the others' rate per open, and logged under 30% of that) and "Bank SMS stopped logging" (6 hours under a fifth of the same 6 hours last week). Dashboard: Auto-logging row. (3) Same-day fixes: `SHORTCUT_GUIDES` on the API (see `server/.env.example`) swaps a guide's iCloud link (and name), turns it off (back to build-it-yourself), caps it at an iOS version, or adds a note on every step; the app keeps the last answer for offline, and a guide whose steps changed starts again from step 1. Never rename `LogBankAlertIntent`, `LogScreenshotIntent` or their parameters: every automation already set up points at them.
- **Launch opening** (`App/LaunchOpening.swift`, the website's opening in the app): the icon, drawn in ~2,300 points (the ₹'s dots, their light, the square's edge; same design as `scripts/make_app_icon.py`), opens out from its edge inward in ribbons onto a tilted dial of 96 ticks in the chain's colours; a light runs round it, the dial widens past the edges, the black lifts and the first screen settles from 96.5% to full size (`VeyaMoneyApp`). Full (3.3 s) the first launch of each version, 2.2× faster on later cold launches, never from the background or with Reduce Motion; a tap skips it; Face ID waits for it. Two SwiftUI Canvases from one set of points (one blurred for the glow). The launch screen is the app's black (`Assets › LaunchGround`, `UILaunchScreen.UIColorName` in project.yml).
- **Face ID lock** (`App/AppLock.swift`): Settings › Privacy. Opens locked, locks again after 30 seconds or more in the background (a quick trip to GPay and back doesn't ask; Face ID's prompt, the photo picker and Sign in with Apple only make it inactive, so they don't count), and covers the screen in the app switcher. The cover (`AppLockCover`) uses the sign-in screen's look: glyph smoke, a dot padlock (`PadlockDots`) that scans while Face ID checks and springs open in lime, then fades. Turning it on checks Face ID first. The switch syncs, and a copy in UserDefaults lets it lock before the account loads. `NSFaceIDUsageDescription` is in `project.yml`.
- **Hide amounts** goes through `store.inr` everywhere, chart axis labels included. Anything you send someone (the balance card and its text, reminders) uses `store.inrShown`, the real figure.
- **Log out** ends the session on the server and stops push to the phone (`SyncEngine.endSession`, then `store.logOut`).
- **Legal**: the in-app Terms and Privacy Policy match the website's text, plus Help and Not financial advice screens (`.help`, `.disclaimer`), opened from Profile. Change the app and `web/src/legal/Legal.tsx` together.
- **Remind** opens the share sheet with the message written (`Design/ShareOut.swift`); "Remind" on a person sends one message for all their groups.
- **Receipts** upload to `/v1/uploads` and their key syncs (`receiptKey` on Txn and GroupExpense); `ReceiptPhoto` fetches one when it isn't on this phone.
- **Sync safety**: Idempotency-Key on every write, `baseVersion` on records and group expense edits.
- **App Store**: `Resources/PrivacyInfo.xcprivacy` (UserDefaults CA92.1; name, email, user ID, financial info, photos, Wren questions, all for app functionality, no tracking). Keep it in step with the App Store privacy answers.

## 1. What the app is

- **Veya Money** (the name people see; the project and targets are VeyaMoney, the bundle ID is `in.veyastudio.veyamoney` and links are `veyamoney://`; the assistant is **Wren**): an iOS-only personal finance + Splitwise-style app for India. **No money movement in the app**: UPI is only a deep-link handoff to GPay/PhonePe/Paytm/BHIM, then "Did the payment go through?".
- The moat is **auto-logging** (bank SMS → Logger).
- Three tabs (floating tab bar): **Goals & plans** (Plan), **Logger** (home), **Groups**.
- **All data comes from the backend** (`../server`, `make up` from the repo root). There is no data in the app: `Sync/SyncEngine.swift` signs in, loads everything into `AppStore`, then saves each change back. The last copy from the server is kept on the phone (`Sync/OfflineCache.swift`), so offline the app opens on it, with a "You're offline" toast; personal changes made offline go up when it's back (group changes only while the app stays open).
- The sign-in buttons are still a prototype: they sign in to the backend's **demo account** (+91 98765 43210, dev OTP `123456`), which the backend seeds with the sample data (`server/prisma/seed-data.json`): "Aarav Kapoor" (`me`, UPI `aarav@okhdfc`), 10 groups, Oct+Nov history.
- Owner: Sid (`sidhxntt`).

### Where the logic lives: the app is frontend-heavy

Most of the product runs on the phone. The iOS app is about 30,000 lines of Swift; the backend (`server/`, see its README and TODO.md) is about 2,000 lines of TypeScript (Nov 2026).

**On the phone:**
- Reading money: SMS, Apple Pay and screenshot parsing, categories, rules, the review queue.
- All money-plan maths: safe to spend, buckets, the 10 plan styles, goal schedules, debt payoff, sinking funds.
- The Invest tab's risk profile and asset split.
- Insights, statements, and how splits and balances are shown.
- The everyday Wren answers, plus all the UI and animation.

**On the server:**
- Accounts and sessions.
- Syncing personal data as records it mostly doesn't interpret.
- Groups: the only place with real shared logic (balances, settle-ups, invites), because several people need one source of truth.
- Push and reminders, receipt storage, and passing open questions to Claude.

**Why it's built this way:**
- Fast, and works offline.
- Private: your SMS never leave the iPhone (only a fingerprint of each syncs); the payments they describe do sync to your account. Keeps DPDP Act exposure small and trust high.
- The server stays small and cheap.

**The trade-offs:**
- Changing on-device logic needs an App Store update.
- An Android or web version would have to rebuild it.

If remote tuning is ever needed, the first candidates to move server-side are the Invest engine's rules and the categorisation rules. Keep everything else on the phone.

## 2. Repo, build and environment

- Path: `/Users/sidhxntt/Desktop/Code/Products/VeyaStudio/VeyaMoney/client` (run `make` here or from the repo root)
- **XcodeGen** project (`project.yml`). iOS 18, **Swift 6** (strict concurrency), iPhone only, portrait.
- Packages: **Inject** (hot reload), **Lottie**.
- Build/run: `make run` (runs `xcodegen generate` first, so **new files are picked up automatically**). `scripts/watch.sh` rebuilds on save. Simulator: iPhone 18 Pro (iOS 27).
- The owner builds and runs on their side, usually with a second Claude session running `watch.sh`. **Code from the design session was never compiled there**, so compile errors are expected after big changes. Fix them in place.
- Owner said: **forget git** (don't commit unless asked).
- Info.plist: `NSCameraUsageDescription` added (in both `project.yml` and `Sources/VeyaMoney/Resources/Info.plist`).

### Key files (Sources/VeyaMoney)

| File | What's in it |
|---|---|
| `Models/Models.swift` | Category (12, with `symbol`, `color`, `swatch`), AccountKey, Person (`isGuest`), FinGroup, DayRange, ExpensePayment, ExpenseItem, GroupExpense, Settlement + SettlementKind, Debt, Txn, Bill, Subscription, Goal, Rule, AppSettings, SplitDefault, Currency |
| `Models/Navigation.swift` | AppTab, GroupTab (activity/balances/insights), Route (pushed screens), AppSheet (sheets), MoneyMove, SettleTarget |
| `Sync/APIClient.swift` | HTTP + session (Keychain, token refresh). Base URL from Info.plist `VeyaMoneyAPIURL` (`VEYAMONEY_API_URL` build setting; `make phone` uses the Mac's LAN IP) |
| `Sync/SyncEngine.swift` | Load on launch / foreground, then watch the store and push only what changed (personal records via `/v1/sync`, groups via `/v1/groups`). Store actions don't know about the server |
| `Sync/SyncCoding.swift` | Rupees ↔ paise, app days (`day` + `monthsAgo`, `DayCalendar`) ↔ real dates, and the app-owned `extra` shapes kept on group rows |
| `Store/AppStore.swift` | `@Observable @MainActor` single store: the calendar (today from the phone's clock), money maths, all actions. Also `ExpenseDraft`, `PersonBalance` at file bottom |
| `Design/Theme.swift`, `Design/Components.swift` | Colours, sticker style, shared components (FormCard, WhiteCard, ToggleRow, InfoRow, InputRow, EmptyState, SegmentedPills, ChipPicker, FlowLayout, PrimaryButton, SmallButton, `fitsSheetToContent`, `sheetDetents`) |
| `Views/Root/RootView.swift` | Tab stacks, floating tab bar, RouteView (all routes), SheetHost (all sheets), alerts. Toasts: `Design/Toasts.swift` (the Construct inline-alert, in its own window over the app) |
| `Views/Groups/GroupsHomeView.swift` | Card stack, balances bottom panel (BalanceRow), GroupCard, DebtRow |
| `Views/Groups/GroupDetailView.swift` | **Huge (~3.4k lines)**: group hero, Activity/Balances/Insights tabs, Insights pages + floating bar, Group settings, sharing (QR, balance card, CSV), Across groups screen, outlined chart components, BarShape |
| `Views/Groups/AddGroupExpenseView.swift` | Add/edit expense (all edge cases), CategoryIcon, DatePickerSheet, AppCalendar, PayMethod, DocumentScanner, ReceiptReader |
| `Views/Groups/GroupExpenseDetailView.swift` | Expense detail, RefundSheet, MoneyMoveSheet (loan / kitty top-up) |
| `Views/Groups/SettleUpView.swift` | Settle up, UPI handoff sheet, MyQRSheet, QRCode |
| `Views/Groups/NewGroupView.swift` | Create group |
| `Views/Onboarding/OnboardingView.swift` | Sign in, then the five profile steps |

Design canvas (claude.ai artifact, Design type): `60304827-c499-42ec-9418-aad003416c3e` with boards `project/Main.dc.html` and `project/Onboarding.dc.html`. The Swift code has moved well past it. Treat the code as the source of truth.

## 3. Design rules the owner has set (follow these everywhere)

1. **Sticker style**: 2pt black (`Theme.ink` #111317) outlines + hard offset shadow (`.sticker(shape)`, `Theme.stickerShadow` = 4). White cards on warm background `Theme.bg`.
2. Colours: Logger header #6FA3FF, Plan #B9A1FF, Groups #FF8A8A (owe) / #3DDC97 (owed). Lime #C8F169 for selected/positive accents. Chart palette `Theme.chartPalette`. Categories use **their own `Category.color`** everywhere (Logger, picker, charts).
3. **Group cards use the Almanac card colours** (`Almanac.tints`: Air pink, Moon teal, Tide orange, Daylight plum, Wind blue) with the film grain (`Almanac.grain`). The old pattern backgrounds are gone.
4. **Every chart has black outlines.** Swift Charts can't outline bars/slices, so Groups uses custom components: `OutlinedColumns`, `OutlinedDonut`, `OutlinedRanges`, diverging rows, and `BarShape`. Only the running total uses Swift Charts (line with a black underline + outlined points).
5. **Bars are square where they touch their baseline/centre line, rounded only at the far end** (`BarShape(end:)`).
6. **No hidden/truncated text.** Use `.lineLimit(2)` + `.fixedSize(horizontal: false, vertical: true)`, never "…".
7. **Breathing room**: text must not sit in card corners. FormCard has 20pt horizontal + 6pt vertical padding; custom cards use 18–20pt.
8. **Sheets follow the app's sheet UI**: present through `store.sheet` / `SheetHost` (corner radius 28, drag indicator), use `SheetHeader`, black primary button, outlined secondary, "Done"/"Cancel" text button. **Sheets fit their content** (`.fitsSheetToContent()`, which also sets a solid white background). Only the two "split with group" sheets keep medium/large detents.
9. Edge-to-edge panels with a top/bottom outline: push **fill and outline together** past the screen edges (`.padding(.horizontal, -Theme.outline)` after the overlay) or a gap appears at the rounded corners.
10. Segmented tabs: soft grey track (`Theme.segment`), white selected pill.
11. Empty states: `EmptyState(systemImage:title:message:tint:actionTitle:action:)` with an outlined icon badge and an optional black button.
12. Plain, friendly copy. No jargon.

## 4. Data model and money maths (key facts)

- **Calendar**: today comes from the phone's clock (`store.today`, `monthName`, `monthShort` are computed). Dates are stored as day of the month + `monthsAgo`; `Sync/SyncCoding.swift`'s `DayCalendar` turns them into real dates for the server. Across months the app uses **ordinals** (days since 1 Jan of this year): `store.ordinal(day:monthsAgo:)`, `ordinal(of: Date)`, `date(ordinal:)`, `date(day:monthsAgo:)`, `shortDate`, `dateLabel`, `todayDate`, `dayAndMonthsAgo(_:)`, `shortMonthName(ago:)`.
- `GroupExpense`: `paidBy` (primary payer), `payments: [ExpensePayment]` (empty means paidBy paid all), `paidAmounts` / `payers` computed, `splits: [person: ₹]`, `day` + `monthsAgo`, `category`, `note`, `method`, `receipt: Data?`, `items` + `extras` + `discount`, `currency` + `foreignAmount` (`amount` is always ₹), `reimbursed` (no UI now), `refunded`.
- `Settlement`: `from`, `to`, `amount`, `day`, `monthsAgo`, `kind` (`settle` / `loan` / `kitty` / `onBehalf`), `note`. Paid-on-behalf is stored as a **pair**: the second one has `note = "pair:<firstID>"` and is hidden in Activity.
- `FinGroup`: `members`, `colorIndex`, `tripMode`, `simplifyDebts`, `meta`, `budget`, `defaultSplit`, `countInSpending`, `hasKitty`, `presence: [member: DayRange]`.
- **Kitty** is a pseudo-person `kitty-<groupID>` (Person with `isGuest: true`, name "Kitty"). Money in the pot = `-nets[kitty]`. Turning the kitty off with money left asks first, then `emptyKitty` records payouts (kind `.kitty`, note "Kitty payout").
- **Guests**: `store.addGuest(named:)` creates a Person with `isGuest: true` (excluded from `contacts`).
- `store.nets(groupID)` uses `paidAmounts`. `debts(groupID, simplified:)` gives simplified (greedy) or person-to-person; with several payers, shares are owed to payers in proportion to what they paid. `myDebts`, `debtAges`, `participants`, `balancesAcrossGroups`, `settleEverything`, `possibleDuplicate`, `isPresent`.
- Logger link: `syncTxn(for:)` keeps one Txn per group expense (your share; source = your payment method; `notSpending` = reimbursed; only for this month). `recordSettlement` only adds a Txn when you're involved (`settlementID` links them for undo). Deleting a group expense removes manual rows but **reverts bank/SMS payments to personal**.
- `isCounted` skips txns of groups with `countInSpending == false`.

## 5. Groups: what's built

**Groups home**: stacked pattern cards (tap to bring forward, fly-in), Trip/Simplify badges on cards, header totals, **people icon → Across groups**, + new group. Bottom panel: group name, "Open group", Coming back / You pay tiles, "Owed to you" / "You owe" rows (bell remind, Settle up), Remind all, centred "All settled" state.

**Group screen**: pattern hero (name, members, Trip/Simplify badges, net), Add expense / Settle up / ⚙. **Collapsible header** (drawer handle; collapsed shows a black name pill centre and badges top-right). Tabs: **Activity · Balances · Insights**.
- **Activity**: day-grouped timeline. Expense rows show the category icon with the payer's avatar badge, "you lent / you borrowed". Settle-up / loan / kitty / on-behalf rows; **tap one to undo**.
- **Balances**: your balances (DebtRow), kitty card, Everyone (guests tagged, kitty "holds ₹"), Between others with **"I'll pay"** (pay on behalf), **Lend money**, **Across groups**.
- **Insights** with a floating bar: **Overview**, kept to what answers a question (group spend and your share, month vs last month, spend by day (tap to select), where it went, who paid, whose turn to pay, one Ask Wren). Who owes whom is the Balances tab's, not repeated here. **Trip mode** page (pace, budget, budget burn, shareable trip wrap; off-state card with "Turn on"). **Simplify debts** page (savings dots + simplified payments; off-state card with "Turn on").

**Group settings** (four parts on its own floating bar, `GroupSettingsBar`: Details, Splitting, Members, Share): live preview, name, subtitle, background; Simplify, Default split, Count in my spending, **Group kitty**; Trip mode + budget + **who was there when** (per-member date range); Members (balance, remove when settled, add contacts); **Invite & share** (invite link from the server (`veyamoney://invite/<code>`, https once there is a domain), invite QR sheet, **balance card** sheet (image + text), CSV export); Delete group (sticker button).

**Add / edit expense** (`AddGroupExpenseView(groupID:expenseID:)`): duplicate warning banner; amount card on the group pattern (category icon, description, big amount, **currency picker + editable rate**, date chips + app calendar sheet); scan receipt (VisionKit; device only) / from photo (PhotosPicker) with on-device OCR (`ReceiptReader`) filling amount + title; 12-category icon grid; Paid by (avatars, **+ Someone else** guest, kitty) or **Several payments** (person, ₹, method, label); Paid with (UPI/Cash/Card/Bank); Split: Equally / Exact ₹ / % / Shares / **Items** (prices, who had it, tax %, tip, discount), "One person owes it all", + Guest, presence-aware equal split; Note; bottom bar with your share + what's missing.

**Expense detail**: payments, details (method, currency, refunded, note), items, receipt (share), split, category, **Edit**, **Record a refund**, Delete.

**Insights are kept lean** (18 Dec 2026): a card stays only if it answers a question someone acts on, and each figure shows once. Before adding a chart, check the same figure isn't already on that screen, its neighbour or the tab it belongs to.

**Across groups** (`.acrossGroups`): People tab (net per person, per-group breakdown, settle all) and Insights tab (totals, person by person, group by group, open the longest).

**Settle up**: chips per debt; pay via UPI apps / copy UPI / cash; receive: show my QR (group pattern) / copy / remind / mark received.

**New group**: preview card, name & look, people chips (+ someone new, add everyone), Simplify debts, default split, trip mode + budget, bottom bar.

## 5b. Logger: what's built (Nov 15)

- **Only this month on the home list.** `Txn.monthsAgo`; earlier months live in Past months (`LoggerMonthsView.swift`: month list, month-by-month chart, one month's page with summary, Where it went, Day by day calendar heat map, Where you spent most, payments). Months with nothing logged are skipped.
- **Kinds of row** (`TxnKind`): expense, received / paidBack (settle-ups), income, refund (comes off its category), transfer (own accounts, never counted), atm (cash; counted when the cash is spent). Only `.expense` counts as spending (`isCounted`); refunds are subtracted in `spendByCategory`.
- **Automatic capture** (`Store/AlertParser.swift`, `Store/LoggerStore.swift`): `AlertParser.parse` reads Indian bank SMS/emails (amount, debit/credit, account last 4, VPA/merchant, Avl bal, ATM, refund, salary, interest, card bill, self-transfer). `MerchantNames.clean` turns VPAs/UPI strings into names and guesses a category. `ingest` applies rules (with `Rule.autoConfirm` to skip review or auto-split), catches duplicates (same amount ±1 day, or a recurring entry now confirmed), updates `balances`, and ties credits to the money plan's incomes (`plannedIncomeIndex`).
- **Shortcuts / Siri** (`App/VeyaMoneyIntents.swift`): Log bank alert (Message automation), Log Apple Pay payment (Wallet automation), Log payment screenshot (Vision OCR), Log an expense, Log money in, plus App Shortcuts phrases. They use `AppStore.shared`.
- **Widgets** (`Sources/VeyaMoneyWidgets`, new app-extension target in project.yml): Quick log small/medium/lock screen, opening `veyamoney://add|income|review|months|week` (handled by `AppStore.handle(_:)`). The Makefile re-signs the .appex too.
- **Manual entry** (`AddExpenseView.swift`): Spent / Money in, date (6 months back), scan bill, screenshot, paste alert, 12 categories or 7 income types, paid with, split into categories (`Txn.parts`), split with a group, don't count (reason), repeat every month (`Recurring`, run by `runRecurring()` at launch), note + receipt, part of income to a goal. Edit uses the same screen (`.editTxn`).
- **Review inbox**: paste an alert / pick a screenshot at the top; money in can be income, a refund, someone paying you back (records a group settle-up), or a transfer.
- **Home**: Money in / Spent / Left / Cash card, filters All / Personal / Shared / Money in, Past months button. Weekly summary screen (`WeeklySummaryView.swift`), recurring list (`RecurringView`), unusual-spend / weekly / low-balance notifications (`loggerNotifications`).
- **Not possible without a server**: email forwarding to a Veya Money address and Account Aggregator statements; both are marked "Coming soon" in Settings with the on-device alternative.
- **Shared with the money plan (Goals & plans, `Store/MoneyPlan.swift`)**: planned incomes and EMIs live in `planner`. Logger shows EMI rows with `emiLabel` (billID `emi-<id>`) and ticks planned incomes off when their credit arrives.

## 6. Still not done / known gaps

- **Trip mode doesn't suggest auto-logged payments** (no code reads it for the review inbox). Suggestions come only from rules.
- **No persistence, no backend, no real invites/sync**. The invite link is a placeholder.
- **Remind** only shows a toast (no WhatsApp share sheet). The "we'll confirm from the bank SMS" promise isn't implemented.
- Kitty as a payment counterparty in Settle up has no UPI ID.
- Items in a foreign currency are stored in ₹. Editing such an expense resets it to INR.
- `reimbursed` is still in the model/store but its toggle was removed from Add expense at the owner's request.
- Possibly-unused helpers in GroupDetailView after the chart rewrite (`dayAxis`, `amountAxis`, `nameAxis` may now only produce warnings).
- **Not compiled** after the latest batches: edge cases, outlined charts, BarShape, collapsible header, New group rewrite, EmptyState restyle, padding changes. Expect a few compile errors. Likely spots: tuple key paths, `UnevenRoundedRectangle` initialiser labels, ToolbarContent `if #available`, PhotosPicker/Menu label isolation (PhotosPicker labels must be plain View structs, see `QuickFillLabel`).

## 7. Ideas discussed but not built

- Trip mode: real suggestions in the review inbox, trip dates with auto-off and a "trip ended" wrap, catch up on missed payments.
- Simplify: highlight Balances changes when toggled; note when simplified payments pair strangers.
- Kitty: "remove all kitty entries" option.
- Remember the collapsed header per group.

## 8. Working style the owner expects

- Make the change directly in the repo. Keep replies short, plain-language and organised. Explain what changed on screen, not the code.
- When the owner sends a screenshot with "fix ui", fix that thing **and** the same pattern everywhere else.
- Don't add options that do nothing; if something only looks implemented, say so.
- Another Claude session may be editing the same files (it adds `TEMPVERIFY` test edits and removes them). **Re-read a file right before editing** and never overwrite its fixes.
