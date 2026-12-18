# Veya Money: what's left

The backend skeleton is complete and tested (`make test`). Everything below is what remains. Tags like
`TODO(apple-key)` match comments in the code, so `grep -rn "TODO(" src` finds each spot.

## 1. Needs from you (accounts and keys)

Each item works without the key and turns on once it's set in `.env` (then `docker compose restart api worker`).

- [ ] **Anthropic API key** → `ANTHROPIC_API_KEY`. Turns on `/v1/ai/chat` and `/v1/ai/chat/stream`.
- [x] **Apple Developer: App IDs** `in.veyastudio.veyamoney` (Sign in with Apple + Push) and `in.veyastudio.veyamoney.widgets` (none). Registered 2 Dec 2026.
- [x] **Sign in with Apple key** `YA3A6RFV68` → `server/secrets/` (git-ignored), `APPLE_TEAM_ID`, `APPLE_SIGNIN_KEY_ID`, `APPLE_SIGNIN_KEY_PATH` set in `.env`.
  - Lets account deletion revoke Apple sign-in (App Store rule 5.1.1(v)). Set the same three on the production host.
- [x] **APNs key** `SQKVGVMWY5` (team scoped, Sandbox & Production) → `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_KEY_PATH` set in `.env`. Test with `POST /v1/devices/test` on a real iPhone.
  - Check both keys with Apple: `node secrets/check-apple-keys.mjs` (expects SIWA 200 and APNs 400 BadDeviceToken).
- [ ] **Google sign-in** `TODO(google)`
  - [ ] A Google Cloud project with the **OAuth consent screen** set up: app name Veya Money, support email,
        privacy policy URL (the website's /privacy), scopes `openid email profile` only.
  - [ ] An **iOS** OAuth client for bundle `in.veyastudio.veyamoney`. Put its id in `GOOGLE_CLIENT_ID`
        (`client/project.yml`) and in `GOOGLE_CLIENT_IDS` here, then `make up` (a plain restart doesn't re-read `.env`).
- [x] ~~SMS for sign-in codes~~: not needed. The app signs in with Apple or Google only (2 Dec 2026), and phone
      sign-in was removed from the server (3 Dec 2026). Phone numbers stay on accounts and group members.
- [x] **A domain for invite links**: `veyamoney.netlify.app` for now. The website serves `/.well-known/apple-app-site-association` itself and proxies `/invite/*` to the API's page (`web/public/_redirects`, `src/lib/invitePage.ts`), so the link stays on the domain the app opens. It's set in `APP_LINK_DOMAIN` in `server/.env` and in `client/project.yml`.
  - [ ] Moving to the final domain: change `APP_LINK_DOMAIN` in both places, add the domain to the Netlify site, and redeploy. The website's files don't name the domain.
- [ ] **UPI name check provider** `TODO(upi-provider)` (optional): for example Razorpay, Cashfree or Decentro VPA validation.

## 2. Backend: left as TODOs in the code

Everything that doesn't need an outside service is built and tested. What's left here only matters
once the matching integration from section 1 is on.

- [x] **Link Apple to an account**: `POST /v1/me/link/apple` attaches Sign in with Apple to the signed-in account (Edit profile › Sign in with Apple › Link), so it doesn't make a second one. `POST /v1/me/link/google` does the same for Google (Edit profile › Sign in with Google › Link); `409 google_in_use` if it's on another account.
- [x] **Merging accounts**: linking an Apple or Google account that has its own account offers to merge it (Edit profile asks first). `services/merge.ts`; refused while both are in the same group.
- [x] **Apple nonce**: the app sends one with every Apple sign-in, so `APPLE_REQUIRE_NONCE` now defaults to `true`.
- [ ] `TODO(upi-provider)`: return the account holder's name from `/v1/upi/verify`.
- [ ] `TODO(app-store)`: set `APP_STORE_URL` so the invite page can link to the App Store.
- [x] **Wren usage cap**: tokens per user per day are capped (`AI_DAILY_TOKENS`, default 200,000) on top of 60 requests an hour, and each request's tokens are logged and stored in `ai_usage`.

## 3. iOS app: what's left to connect

Already wired: the API client (base URL per build, bearer token, refresh on 401), the session in the
Keychain, the profile (`PATCH /v1/me`), delete account, personal sync and group sync. All the app's data
loads from the backend; there's no sample data in the app any more.

Sign-in is Apple or Google. The app never asks for a phone number.

- [x] **Demo account** (debug builds only): "Use the demo account" on the sign-in screen signs in to the seeded account through `POST /v1/auth/dev`, which exists only outside production (`DEV_SIGN_IN`).
- [x] **Sign in with Apple** (`Sync/AppleSignIn.swift`): nonce, identity token, code and first-time name go to `/v1/auth/apple`. The entitlement is in `project.yml`; the App ID needs the capability on, and revoking on delete needs the key from section 1.
- [x] **Google sign-in** (`Sync/GoogleSignIn.swift`, no Google SDK): Google's page in `ASWebAuthenticationSession`, OAuth code + PKCE, then the `id_token` and its nonce go to `/v1/auth/google`. Works once `GOOGLE_CLIENT_ID` is set (section 1); until then the button says it isn't set up.
- [x] **Log out** (Profile): saves what's unsent, then `POST /v1/auth/logout` with the push token, then clears the Keychain. A session the server already ended just clears.
- [x] **Idempotency-Key** on every sync write (`SyncEngine.write`): one key per write until it gets through, so a retry replays the first answer.
- [ ] **Sync polish:**
  - [x] A reload pulls only what changed since the last pull (personal records and each group), with a full pull a day after the last one. The cache is in memory, so a launch still pulls everything.
  - [x] `baseVersion` on personal records and group expense edits. A conflict keeps the other phone's copy: a toast, then a reload that shows it.
- [x] **Invites**: Invite people (group settings) makes a link with `POST /v1/groups/:id/invites` and shows it as a QR to share or copy. `veyamoney://invite/CODE` and `https://<domain>/invite/CODE` open the join sheet (`GET /v1/invites/:code`, pick who you are, `POST …/accept`).
  - [x] Associated Domains: `applinks:$(APP_LINK_DOMAIN)` in `project.yml`. The App ID needs the Associated Domains capability (automatic signing can add it).
- [x] **Push** (`Sync/Notifications.swift`): asks after sign-in, registers, `POST /v1/devices` (sandbox for debug builds), and opens the payload's `link`. The `aps-environment` entitlement is in `project.yml`. Pushes arrive once the APNs key is in. The phone also posts its own notifications for To review, money in, budgets (80% and over) and the Sunday recap.
- [x] **Receipts** (`SyncEngine.uploadReceipts`, `Design/ReceiptPhoto.swift`): photos upload before each save (JPEG/PNG/HEIC/PDF as they are; anything else, or over 10 MB, as a smaller JPEG) and their `key` goes on the payment (`receiptKey` in the record) or the group expense. Other phones fetch them when shown.
- [x] **Wren** (`Store/WrenServer.swift`): questions the phone can't answer go to `/v1/ai/chat` with a compact `context` (spending by category, budgets, goals, bills, EMIs, incomes, group balances; never messages). The reply's first action shows as its button (`openInvest` added). Offline, or with no key (503), the phone's own answer stands. Answers that need the key start working once it's in.
  - [x] The in-app Privacy Policy (and the website's) says what the summary holds and that Claude, by Anthropic, writes those answers.

## Performance (done, Dec 2026)

- Wren on Anthropic's SDK with effort `low`, `max_tokens` 2,000, default fallback and a plain reply when it declines.
- Refresh tokens rotate on one session row; live sessions cached in Redis for a minute.
- Sync push writes a batch in one statement; group pushes are queued after their transaction commits.
- Members' nets and group totals stored (`group_members.net`, `groups.total`); `GET /v1/groups` is one query.
- `POST /v1/groups/changes` for every group at once; the app uses it and skips a reload within 30 s of the last.
- gzip responses (not Wren's stream), indexes for the change feed and expense list, `DB_POOL_SIZE`.
- Rate limits shared through Redis; `Idempotency-Key` claimed before the write runs.
- Daily reminders filtered by due day in SQL and queued in bulk; cleanup drops Wren usage after 90 days and group activity after a year.
- Texted sign-in codes are switched off in production until an SMS provider is set.
- Observability: Prometheus metrics (`/metrics`), `make observe` (Grafana, Prometheus, Loki, Alloy, a ready dashboard), and an Alloy config for Grafana Cloud (`ops/grafana-cloud/`).
- Not done, on purpose: splitting the `settings` record (it's about 2 KB) and a commit-order sync cursor (the daily full pull is cheap with gzip).

## 4. Going live (parked)

- [ ] Hosting for the API and worker, managed Postgres and Redis, and S3 in ap-south-1. Set `NODE_ENV=production` and a real `JWT_SECRET`.
- [ ] Domain and https, backups, error tracking, uptime alerts, and tests on GitHub Actions.
  - Error tracking and alerts are built: set `SENTRY_DSN` on the API and worker, import `ops/grafana-cloud/alert-rules.yaml` with a contact point, and add the Synthetics HTTP check on `/health` (see README › Observability).
- [ ] Run the migration drift check in the README once.
- [ ] Terms and privacy policy covering SMS reading, Anthropic, and the DPDP Act.
