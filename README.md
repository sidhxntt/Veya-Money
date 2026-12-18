<p align="center">
  <img src="client/Sources/VeyaMoney/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="120" alt="Veya Money app icon">
</p>

<h1 align="center">Veya Money</h1>

<p align="center">
  A personal finance and bill-splitting app for iPhone, made for India: log what you spend almost without typing,<br>
  plan where your money goes, and split costs with friends and groups.
</p>

<p align="center">
  <img alt="iOS 18+" src="https://img.shields.io/badge/iOS-18%2B-000000?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/UI-SwiftUI-0A84FF">
  <img alt="Express 5" src="https://img.shields.io/badge/backend-Express%205-000000?logo=express&logoColor=white">
  <img alt="TypeScript" src="https://img.shields.io/badge/TypeScript-Node%2022-3178C6?logo=typescript&logoColor=white">
  <img alt="Prisma 7" src="https://img.shields.io/badge/ORM-Prisma%207-2D3748?logo=prisma&logoColor=white">
  <img alt="PostgreSQL 16" src="https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white">
  <img alt="Docker" src="https://img.shields.io/badge/dev-Docker-2496ED?logo=docker&logoColor=white">
</p>

---

## What it does

| Area | What you get |
|---|---|
| **Logger** | Every payment this month, with money in, spent and left. Past months get their own pages: where it went, day by day, and where you spent most |
| **Automatic logging** | Reads Indian bank SMS alerts through a Shortcuts automation, cleans up UPI names and guesses the category. Rules can confirm or split a payment for you |
| **Quick entry** | A keypad with quick amounts, a bill scan, a screenshot or a pasted alert to fill it in; split a payment across categories or with a group |
| **Review inbox** | Anything the app wasn't sure about, to sort as spending, income, a refund, someone paying you back or a transfer |
| **Goals and plans** | Ten money-plan styles (percent split, every rupee a job, envelopes and more), budgets as pots, goals with dates, EMIs, bills and subscriptions, and what's safe to spend |
| **Invest** | A short risk quiz and a suggested asset split |
| **Groups** | Shared expenses with equal, exact, percent, share or item-by-item splits, several payers, guests and a group kitty. Trip mode with a budget, simplified debts and settle-ups |
| **Group insights** | Who paid, who owes whom, where the money went, and a shareable trip wrap |
| **Settle up** | Pay through your UPI app (GPay, PhonePe, Paytm, BHIM) or show your QR. The app never moves money itself |
| **Wren** | Answers about your own spending, on the phone first, with harder questions sent to Claude through the backend. A line from Wren sits on every insight, and a tap asks about that card |
| **The Money Edit** | A weekly magazine on how Indians spend, save and invest, written on the backend from trusted Indian sources, every story with its link |
| **Shortcuts and widgets** | Siri and Shortcuts actions to log a bank alert or an expense, and home and lock screen widgets for a quick log |

## How it's built

```
┌──────────────────────────────┐        sign-in, sync, groups         ┌───────────────────────────────┐
│  client/  iOS app            │  ──────────────────────────────────▶ │  server/  Express backend     │
│  SwiftUI · Observation       │                                      │  Postgres 16 · Redis · BullMQ │
│  SMS parsing, plans, goals,  │  ◀──────────────────────────────────  │  S3 (receipts) · APNs         │
│  insights: on device         │        records pulled by cursor      │  Claude for Wren              │
└──────────────────────────────┘                                      └───────────────────────────────┘
```

- **A thick client.** Most of the product runs on the phone: reading bank alerts, categories and rules, all the money-plan maths, the Invest engine, insights and how splits are shown. Your SMS never leave the iPhone; the payments they describe (amount, name, date, category) sync to your account, with only a fingerprint of the message.
- **A small backend.** Personal data syncs as records the server mostly doesn't read: the newest edit wins, deletions are tombstones, and devices pull changes by cursor. Groups are the one place with shared logic (balances, settle-ups, invites), because everyone in a group needs one source of truth.
- **Works offline.** The app loads everything from the backend and saves each change back. It also keeps the last copy on the phone (`Sync/OfflineCache.swift`, deleted on sign-out), so offline it opens on that copy and sends personal changes when it's back online.

| | Stack |
|---|---|
| App | Swift 6, SwiftUI, Observation, Vision and VisionKit (OCR, bill scanning), PhotosUI, App Intents, WidgetKit, [Lottie](https://github.com/airbnb/lottie-ios), [Inject](https://github.com/krzysztofzablocki/Inject) for hot reload. The Xcode project is generated with XcodeGen |
| Backend | Node 22, Express 5, TypeScript, Prisma 7, Zod, BullMQ, the Anthropic API, Vitest |
| Infrastructure | Docker Compose (Postgres 16, Redis 7, RustFS for S3, API, worker) |

## Getting started

You need a Mac with Xcode 27, and Docker Desktop for the backend.

```sh
brew install xcodegen   # required: the Xcode project is generated from client/project.yml
brew install watchexec  # optional: instant reloads for `make watch` (it polls without it)

make up                 # start the backend and seed the demo account
make run                # build and open the app on the simulator
```

Everything the app shows comes from the backend, so start it with `make up` first. People sign in with Apple or Google. To open the demo account in a debug build, tap **Use the demo account** on the sign-in screen (it uses the backend's development sign-in, `POST /v1/auth/dev`, which doesn't exist in production). Apple or Google sign-in makes a new, empty account; Google needs `GOOGLE_CLIENT_ID` set first (see `server/TODO.md`). `SyncEngine` then loads its data and saves every change back.

## Commands

Every command runs from the repo root. `make help` lists them all.

**App**

| Command | What it does |
|---|---|
| `make run` | Build, install and open on the simulator (default `iPhone 18 Pro`) |
| `make watch` | Rebuild and relaunch on every save in `Sources/` or `project.yml` |
| `make phone` | Build, install and open on a paired iPhone (USB or Wi-Fi) |
| `make build` | Build for the simulator only |
| `make generate` | Regenerate `VeyaMoney.xcodeproj` |
| `make simulators` / `make devices` | List simulators / paired devices |
| `make clean` | Remove build output and the generated project |

Pick another simulator with `make run DEVICE="iPhone 17"`, or a specific phone with `make phone PHONE=<udid>`.

**Backend** (in Docker; details in [`server/README.md`](server/README.md))

| Command | What it does |
|---|---|
| `make up` | Start Postgres, Redis, storage (RustFS), the API and the worker, and seed the demo account. API on http://localhost:3000 |
| `make seed` | Put the demo account back exactly as `server/prisma/seed-data.json` has it |
| `make wipe` | Empty the demo account but keep the user (`make seed` refills it) |
| `make test` | Run the backend integration tests |
| `make dev` | Local backend in Docker, then the app on the simulator, signed in to the demo account (no Face ID) |
| `make prod` | The release app on the simulator against the live backend on Railway, freshly installed |
| `make observe` | Everything plus Grafana, Prometheus and Loki, with the Veya Money dashboard and alert rules on http://localhost:3001 |
| `make logs` / `make down` | Follow logs / stop (data is kept) |
| `make help` | List every command (deps, migrate, migration, typecheck, psql, redis, sh, tools, reset, seed-export, image, ...) |

## Project layout

```
.
├── client/                    iOS app
│   ├── project.yml            XcodeGen spec (the .xcodeproj is generated, not committed)
│   ├── Sources/VeyaMoney/
│   │   ├── App/               app entry, Siri and Shortcuts actions
│   │   ├── Design/            theme tokens and shared components
│   │   ├── Models/            data types and navigation
│   │   ├── Store/             AppStore, bank-alert parsing, the money plan
│   │   ├── Sync/              API client and SyncEngine
│   │   ├── Views/             one folder per area (Logger, Plan, Groups, AI, Settings, ...)
│   │   └── Resources/         assets, fonts, Info.plist
│   ├── Sources/VeyaMoneyWidgets/ home and lock screen widgets
│   └── scripts/               simulator helpers, watch, SVG-to-Lottie conversion
├── server/                    Express backend (src/, prisma/, test/, docker-compose.yml)
├── DESIGN.md                  the design system and each tab's look
└── Makefile                   every command, run from here
```

## Documentation

- [`DESIGN.md`](DESIGN.md): colour, type, surfaces, components and motion, tab by tab.
- [`client/HANDOFF.md`](client/HANDOFF.md): what's built in the app, the owner's design rules and known gaps.
- [`server/README.md`](server/README.md): the backend's API, sync and groups rules, configuration, demo data and tests.
- [`server/TODO.md`](server/TODO.md): what's left to build.

## Notes

- **Don't edit `VeyaMoney.xcodeproj`.** It's regenerated on every build. Add files under `client/Sources/VeyaMoney/` and change settings in `client/project.yml`.
- **Names.** People see "Veya Money"; the project and targets are VeyaMoney, the bundle ID is `in.veyastudio.veyamoney` and links are `veyamoney://`.
- **Hot reload.** Views use Inject. With InjectionIII running, saves swap in without a relaunch.
- **Signing on a phone.** Team `NQ55M2U74M`, automatic. Xcode needs an Apple ID on that team (Xcode › Settings › Accounts), or pass an App Store Connect key: `make phone ASC_KEY_ID=… ASC_ISSUER=…`.
- **Simulator window.** Xcode 27 has no Simulator.app; `make boot` opens DeviceHub instead. Bill scanning needs a real camera, so try it on a phone with `make phone`.
- **A phone reaches the backend** at the Mac's LAN address, which `make phone` passes in for you.
- **Reading the app's logs.** The app logs to Apple's unified log (`client/Sources/VeyaMoney/App/Log.swift`) under the subsystem `in.veyastudio.veyamoney`, in the categories `sync`, `auth`, `capture` (Shortcuts and the waiting queue), `push`, `network` (route, HTTP status, time and the server's `X-Request-Id` for every request), `wren` and `app`. On a phone: Console.app → pick the iPhone → Start → filter `subsystem:in.veyastudio.veyamoney` (add `category:sync` to narrow it; turn on Action › Include Debug Messages for the chatty lines). For the simulator: `xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "in.veyastudio.veyamoney"'`. Logs carry kinds, counts, row ids, statuses and durations only, never amounts, names, merchants, message text, UPI IDs, tokens or emails. A request id from the log finds the same request in the backend's logs.
- **Crash reports (Sentry).** Off until a DSN is set: put it in `SENTRY_DSN` in `client/project.yml` (or pass `SENTRY_DSN=…` to xcodebuild). Debug and simulator builds stay off unless `SENTRY_DEBUG_ENABLED` is `YES`. It sends crashes, app hangs and a few failures the app reports itself (a sync save or load the server failed, a Shortcuts capture that couldn't load the account in the background), tagged with area, phase, channel and HTTP status only. No tracing, profiling, session replay, screenshots or view hierarchy; breadcrumbs and events are scrubbed in `App/Diagnostics.swift`; the user is the account id alone. Release builds upload their dSYMs when `SENTRY_ORG` and `SENTRY_PROJECT` are set in `project.yml`, `SENTRY_AUTH_TOKEN` is in the environment (never in the repo) and `sentry-cli` is installed (`brew install getsentry/tools/sentry-cli`); otherwise the build prints a note and goes on. In Sentry's project settings, turn on "Prevent Storing of IP Addresses" and keep Data Scrubbing on.

## Status

Veya Money is in active development. The app and backend are connected end to end and run against a seeded demo account. Apple and Google sign-in, invites, push and Wren's server answers are wired; they need the outside accounts and keys in [`server/TODO.md`](server/TODO.md) section 1 (Apple keys, a Google client id, APNs, Anthropic, a domain) to work for real. The full list is in [`server/TODO.md`](server/TODO.md).
