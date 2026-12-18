# Veya Money backend

The API behind the Veya Money iOS app. It handles accounts (Sign in with Apple and Google), sync of your personal data across devices, shared groups (expenses, splits, balances, settle-ups and invites), push notifications, receipt uploads and Wren.

**What's left** (keys you need to add, the app wiring, going live) is all in [TODO.md](TODO.md).

Stack: Node 22, Express 5, TypeScript, Prisma 7 and Postgres 16. BullMQ on Redis runs the jobs, RustFS stands in for S3 locally, and APNs sends push.

## Where the logic lives: the app is frontend-heavy

Most of the product runs on the phone. The iOS app is about 30,000 lines of Swift; this backend is about 2,000 lines of TypeScript (Nov 2026).

**On the phone:**
- Reading money: SMS parsing, categories, rules, the review queue.
- All money-plan maths: safe to spend, buckets, the 10 plan styles, goal schedules, debt payoff, sinking funds.
- Grow: the basics, what you keep, and each goal by when its money is needed.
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

## Run it

You only need Docker Desktop.

```sh
cd server
make up        # builds, migrates, seeds, starts everything
make logs      # API + worker logs
```

| What | Where |
|---|---|
| API | http://localhost:3000 (`/health` to check) |
| Storage console (RustFS) | http://localhost:9001 (veyamoney / veyamoney-secret) |
| Postgres | localhost:5432 (veyamoney / veyamoney, db `veyamoney`) |
| Redis | localhost:6379 |
| Adminer (`make tools`) | http://localhost:8080 |

To open the demo account from a debug build, tap **Use the demo account** on the sign-in screen. It calls `POST /v1/auth/dev`, the development sign-in (below), which only exists outside production. From a terminal: `curl -X POST localhost:3000/v1/auth/dev`. The app itself only offers Apple and Google.

The seed gives the demo account everything the app shows: about 100 payments across five months, bills, subscriptions, budgets, goals, rules, the money plan, contacts and ten shared groups. It lives in `prisma/seed-data.json` (money in paise, ids as the app made them). To change the demo data, change it in the app, then `make seed-export` writes the account back to that file. `make reset` brings it back to the file.

Other commands are listed by `make help`: `make test`, `make migration name=…`, `make seed`, `make seed-export`, `make reset` (wipes all data), `make psql`, `make deps` (after changing package.json).

**On a real iPhone**, the phone can't reach `localhost`. Point the app at `http://<your-mac-LAN-IP>:3000`, and start with `S3_PUBLIC_ENDPOINT=http://<your-mac-LAN-IP>:9000 make up` so receipt upload links work too.

## What runs

- **migrate** generates the Prisma client and runs `prisma migrate deploy`, then exits. The API and worker wait for it.
- **api** runs `tsx watch`. Your source is mounted in, so saving a file restarts it.
- **worker** runs BullMQ jobs:
  - `push` sends through APNs. Without APNs keys it only logs the push.
  - `reminders` runs daily at 09:00 IST and pushes for unpaid bills and EMIs due today or in 3 days.
  - `cleanup` runs daily at 03:30 IST. It deletes `Idempotency-Key` replies after 24 hours, expired sessions, and invites a week after they expire.
- **postgres**, **redis**, **storage** (RustFS, a local S3; plus **storage-init**, which makes the `veyamoney-receipts` bucket).

## Conventions

- **Money is integer paise everywhere**: ₹1,234.50 is `123450`. The server never stores rupees as floats.
- **The client makes the ids** (UUIDs) for groups, members, expenses and settlements. Creating the same id twice returns what's there, so an offline phone can retry safely.
- **`Idempotency-Key` header**: on any write, the first response is stored for 24 hours and replayed for repeats.
- **Errors** always look like `{ "error": { "code", "message", "details?" } }`. The `message` is written to show the user as-is.
- **Auth**: a 15-minute access token (`Authorization: Bearer …`) plus a 60-day refresh token.
  - Refresh tokens rotate on the same session row (the previous hash is kept). Reusing an old one signs out every device.
  - A live session is remembered in Redis for a minute, so most requests skip the sessions table; ending a session forgets it at once.
  - Logging out or deleting the account cuts access off at once.

## Endpoints

All `/v1` routes except `/v1/auth/*` need a bearer token.

**Auth**
- `POST /v1/auth/apple` `{identityToken, authorizationCode?, nonce, name?, deviceName?}` → `{accessToken, refreshToken, expiresIn, user, isNew}`. The nonce is required unless `APPLE_REQUIRE_NONCE=false`.
  - `nonce` is the raw value whose SHA-256 the app put in the Apple request.
  - `authorizationCode` is swapped for Apple's refresh token (kept encrypted) so it can be revoked on delete.
- `POST /v1/auth/google` `{idToken, nonce?, deviceName?}`: same response. Needs `GOOGLE_CLIENT_IDS`. With `nonce`, the token must carry the same one.
- `POST /v1/auth/dev` `{phone?, name?, deviceName?}`: **development only**, same response. Signs in as the account with that number (made if there isn't one), or as the seeded demo account with no number. There's no check, so it only exists when `NODE_ENV` isn't `production` and `DEV_SIGN_IN` is on (the default outside production); otherwise it's a 404 like any unknown route, and the API won't start in production with `DEV_SIGN_IN` on. It logs the user id, never the number. The tests sign in through it.
- `POST /v1/auth/refresh` `{refreshToken}` → a new pair.
- `POST /v1/auth/logout` `{deviceToken?}`

**Me**
- `GET /v1/me`
- `PATCH /v1/me` `{name?, upi?, gender?}`: name and UPI are copied into every group you're in.
- `POST /v1/me/link/apple` `{identityToken, authorizationCode?, nonce}`: attaches Sign in with Apple to this account, so "Continue with Apple" opens it. An Apple Account that already has its own account gets `409 apple_in_use` (`details.canMerge`); send the same request with `merge: true` to merge that account into this one: its records (this account's win where both have one), group memberships, devices, receipt photos and sign-ins move over, and it's deleted. Refused with `409 merge_shared_group` while both accounts are in the same group.
- `POST /v1/me/link/google` `{idToken, nonce?}`: the same for Google (`409 google_in_use`, `merge: true` to merge). Saves Google's email if the account has none.
- `DELETE /v1/me`: deletes the account, its receipt photos, and revokes Sign in with Apple.
  - In groups you stay as "Deleted user" (role `deleted`) so the history and balances stay correct. Nobody can join as you through an invite.
  - Groups you owned pass to their longest-standing member with the app.

**Personal sync** (transactions, bills, subscriptions, EMIs, income, budgets, goals, rules, recurring, lent, savings, contacts (`person`), plan, settings)
- `GET /v1/sync/pull?since=<cursor>` → `{changes, cursor, hasMore}`. Keep the cursor, and repeat while `hasMore`.
- `POST /v1/sync/push` `{changes:[{entity, id, op:"upsert"|"delete", data?, baseVersion?}]}` → `{applied, conflicts}`
  - Each entity checks only the fields the server relies on. Anything extra is stored as sent, so the app can add fields without a deploy.
  - A stale `baseVersion` comes back in `conflicts` with the server's copy.

**Groups**
- `GET /v1/groups`: yours, with your net in each. `addedBy: {userId, name}` on a group someone put you in without an invite (a member row naming your account) that you haven't kept yet; null otherwise.
- `POST /v1/groups/:id/keep`: keeps such a group. Adding an expense or a settle-up yourself keeps it too.
- `POST /v1/groups` `{id, myMemberId, name, members:[{id,name,phone?,upi?,role?,extra?}], tripMode?, simplifyDebts?, extra?, myExtra?, …}`
  - Member `role` is `member`, `guest` (someone outside your contacts, for one expense) or `kitty` (the group's shared pot). The server also sets `owner` and `deleted`.
  - `extra` on groups, members, expenses and settlements is the app's own JSON (card subtitle, which contact a member is, payment breakdowns, the kind and day of a settle-up). The server stores and returns it without reading it; up to 20 KB.
  - `method` on expenses and settlements is free text up to 30 characters (UPI, Cash, GPay…).
- `GET`, `PATCH`, `DELETE /v1/groups/:id`. Only the owner can delete.
- `POST /v1/groups/:id/members`, `PATCH`/`DELETE /v1/groups/:id/members/:memberId`, `POST /v1/groups/:id/leave`
  - Editing: people with the app edit their own row (others get 403). Anyone can change the name and `extra` of someone without the app, but only the owner can change their `upi` or `phone`, since settle-ups pay to those (403 otherwise; sending the same value is fine).
  - Removing: anyone can remove people without the app (guests, the kitty, people who haven't joined). Someone with the app is removed only by the owner, or leaves with `/leave`. The owner leaves with `/leave` too (`DELETE` on their own row is a 400).
  - Removing a member or leaving needs their balance at ₹0. Except: someone put in without an invite who hasn't kept the group can `/leave` whatever it says they owe; with a balance, their account comes off the place, which stays with its name and balance. `/leave` takes `{block: true}` to also block whoever put them in.
  - A member's `phone` (7 to 15 digits) and `upi` (the profile's pattern) are checked; `""` clears one. Names need a letter or a number and no line breaks.
  - Changing someone else's `upi` or `phone` stamps the row's `contactChangedBy` (a member id) and `contactChangedAt`, shown in the app before paying. Joining as the place, or the person changing their own UPI ID, clears it.
  - Someone put in without an invite who hasn't kept the group gets the "added you" push, and no other group pushes until they keep it.
  - Nobody else can remove the owner. When the owner leaves, the longest-standing member with the app becomes the owner.
  - People who have left can't be in new expenses or settle-ups, but old expenses with them can still be edited.
- `GET /v1/groups/:id/expenses?before=YYYY-MM-DD`
- `POST /v1/groups/:id/expenses` `{id, title, amount, spentOn, payers:[{memberId,amount}], splits:[{memberId,amount}], …}`
  - Payers and splits must each add up to the amount.
  - `receiptKey` must be one you uploaded (`receipts/<your user id>/…`), or on an edit the one already on the expense. Anything else is a 400.
- `PATCH /v1/groups/:id/expenses/:eid` (send `baseVersion`; a 409 includes the server's copy), `DELETE` the same path.
- `POST /v1/groups/:id/settlements` `{id, fromMember, toMember, amount, method?}`, `DELETE /v1/groups/:id/settlements/:sid`
- `GET /v1/groups/:id/balances` → each member's net and who pays whom (simplified if the group has that on).
- `GET /v1/groups/:id/changes?since=<cursor>`: everything that changed in the group, for offline sync.
- `POST /v1/groups/changes` `{since: {groupId: cursor}, limit?}` → `{groups: {groupId: changes}}`: the same for several groups in one request (what the app uses). Groups you're not in are left out.
  - With `limit` (1 to 2000; both endpoints), each group's reply holds every changed member and at most `limit` expenses and settle-ups in feed order, with `more: true` when there's another page from the returned cursor. Without it, everything at once (older apps).
- Each member's net and each group's total are stored and recomputed in the same transaction as every expense or settle-up change, so `GET /v1/groups` and simplified balances never re-add the history.
- `GET /v1/groups/:id/activity`

**Invites**
- `POST /v1/groups/:id/invites` `{memberId?}` → `{code, link: "veyamoney://invite/CODE", expiresAt, memberId}`. Valid for 14 days.
  - No body: the group's own link. Anyone holding it can join.
  - `memberId`: a personal link for one person added by name who hasn't joined. It works once, for them; a new one ends the one before.
- `POST /v1/groups/:id/invites/reset`: ends every group link at once and returns a new one. Personal links stay.
- `GET /v1/groups/:id/invites/:code` → `{live, expiresAt}`: whether a link made earlier still works (not expired or reset; a personal one also not used). The app asks before sharing one again.
- `GET /v1/invites/:code`: group name and members, with who's unclaimed. The kitty and deleted accounts aren't listed. A personal link adds `for: {id, name}` ("Is this you?") and `invitedBy`. Places that share a name each carry a `hint` ("phone ending 42", "UPI ra…@okaxis", "added 4 Mar").
- `POST /v1/invites/:code/accept` `{memberId?}`: claim an existing member ("I'm Rohan") or join as someone new. A personal link always joins as its person. The row takes the account's own name, and a claimed guest becomes a member. Joining as someone new counts towards the 100 people a group holds.
- `DELETE /v1/groups/deleted`: deletes for good every group you made and deleted (Recently deleted, emptied). `{removed}`.
- `PATCH /v1/groups/:id/members/:memberId` also takes `role: "member"` (a one-off guest becomes a member). It never puts an account on a row: a place in a group is joined only from that group's own invite (its group link, or the personal link made for that place). Joining one group joins no other.
- `POST /v1/groups/:id/members/:memberId/unclaim`: the owner undoes a join. The row goes back to "not joined yet" with its balance.
- Opening and accepting share a limit of 30 per 15 minutes per user (`429 rate_limited`), so codes can't be guessed by trying them.

**People**
- `GET /v1/people`: everyone with the app you've been in a group with.
- `GET /v1/people/blocked`, `PUT`/`DELETE /v1/people/:userId/block`: people you've blocked can't put you into a group (they're told what a stranger is told). Only someone you've shared a group with can be blocked.

**Other**
- `POST /v1/devices` `{token, environment: "sandbox"|"production"}`, `DELETE /v1/devices/:token`
- `POST /v1/devices/test` (not in production): sends yourself a push.
- `POST /v1/upi/verify` `{upi}` → `{valid, verified, name}`. Only checks the format until a provider is set.
- **Public, no sign-in:**
  - `GET /invite/:code`: the page people without the app see.
  - `GET /.well-known/apple-app-site-association`: lets iOS open invite links in the app.
- `POST /v1/uploads` `{contentType, size}` → `{key, size, uploadUrl, method, headers, expiresIn}`. PUT the file to `uploadUrl` and save `key` on the expense.
  - `size` is the file's exact size in bytes, 1 byte to 10 MB. It's signed into the URL, so storage refuses a file of any other size.
- `GET /v1/uploads/url?key=`: a 1-hour link to view a receipt. Works for your own receipts or ones in your groups.
- `POST /v1/ai/chat` `{messages, context?, about?}` → `{reply, actions}`.
  - `about` `{title, facts}`: the card in the app the question is about and its figures.
  - Through Anthropic's SDK (two automatic retries): effort `low` (short chat answers), `max_tokens` 2,000, and Anthropic's default fallback model (`fallbacks: "default"`) when the model declines; a declined question gets a plain reply.
  - `actions` are screens Claude offers a button for (`openGoals`, `openInvest`, …).
  - `POST /v1/ai/chat/stream` is the same but streamed: `event: text` many times, then `event: done` with the actions.
  - Needs `ANTHROPIC_API_KEY`. Limits per user: 60 requests an hour, and `AI_DAILY_TOKENS` tokens (in + out, default 200,000) a day, India time. Past the daily cap Wren answers `429 rate_limited` ("Wren has answered a lot today. Try again tomorrow.") until midnight IST.
  - Each answer's tokens are logged and added up in the `ai_usage` table.
  - The phone sends a compact summary of the month as `context`, never raw statements.

## Push notifications

1. In developer.apple.com, create an APNs key (.p8) and put it in `server/secrets/` (git-ignored).
2. In `.env`, set `APNS_KEY_ID`, `APNS_TEAM_ID` and `APNS_KEY_PATH=/app/secrets/AuthKey_XXXX.p8`.
3. Run `docker compose restart worker`.

Simulator and Xcode builds register as `sandbox`; TestFlight and App Store builds register as `production`. Each person's `settings` record (`notifyGroups`, `notifyBills`) is respected. Apple's dead tokens are removed automatically.

## Database changes

Edit `prisma/schema.prisma`, then run `make migration name=what_changed`. That writes a new folder under `prisma/migrations`; commit it.

The first migration (`20261115000000_init`) was written by hand because Prisma's engine couldn't be downloaded where it was made. After your first `make up`, run this once to confirm it matches the schema exactly:

```sh
docker compose run --rm migrate npx prisma migrate diff \
  --from-config-datasource --to-schema prisma/schema.prisma --script
```

That compares the migrated database with the schema. An empty migration (or only a comment) means no drift. If it prints SQL, run `make migration name=fix_drift`.

Sync cursors use Postgres sequences. A write that commits slightly after a later one can, rarely, be skipped by a pull in between. The app should do a full pull (`since=0`) now and then, for example on launch once a day.

## Tests

`make test` runs the integration tests in Docker against a separate `veyamoney_test` database, rebuilt from the migrations on every run. They cover:
- auth, refresh rotation and reuse lockout
- sync and conflicts, idempotent replay
- groups, splits and balances, invites and their rate limit
- who can edit and remove members, receipts on expenses
- settling up and leaving, account deletion
- uploads, reminders and Wren's daily cap
- daily cleanup, receipts removed on account deletion, group ownership hand-over

To run them outside Docker: `DATABASE_URL=postgres://veyamoney:veyamoney@localhost:5432/veyamoney_test npm test`

## Running it

- **Logs**: pino, one JSON line per event in production (readable lines in development). Each request logs its id,
  method, URL, status and time; tokens, codes and nonces are redacted. Pushes log `push sent` / `push failed`.
- **Request ids**: every reply has an `X-Request-Id` (the caller's if it sent one). A 500 includes `requestId` in the
  error, and the app shows its first 8 characters as "ref …", so a report can be found in the logs.
- **Health**: `GET /health` checks Postgres and Redis (503 if either is down). The `prod` image has a Docker
  `HEALTHCHECK` on it; run the worker from the same image with the health check off.
- **Timeouts**: requests 90 s, headers 20 s, keep-alive 65 s (longer than a load balancer's usual 60 s).
- **App config** (`GET /v1/app/config`, no sign-in): `MIN_APP_VERSION` makes older apps show "Update Veya Money"
  (with `APP_STORE_URL` as the button); `FEATURE_WREN` and `FEATURE_INVITES` switch those off in the app and here.
  `PARSER_WORDS` changes the bank SMS reader's word lists without a release (see `.env.example`; raise its version each time).
  A new list is run over a set of sample SMS with a time limit first (`src/lib/parserCheck.ts`): one that takes too
  long stops the server starting, so it never reaches a phone, and each phone times the lists again and keeps its own
  for any that are slow. `DATA_EPOCH` is changed after a database restore and makes every phone fetch everything again
  (steps in `ops/railway-backup/backup.sh`).
- **Releasing**: deploy the server first, always, then submit the app. A new app may rely on a new route or field,
  and an old app must keep working with a new server. Raise `MIN_APP_VERSION` only once the server for it is live:
  the app, its Shortcuts actions (logging a bank SMS in the background) and Siri all check it, and an app below it
  keeps a bank SMS waiting on the phone rather than send it.
- **Unread SMS** (`POST /v1/captures/unread`): the app counts bank SMS it couldn't read, by bank and reason, never the
  text, amounts or names (`veyamoney_sms_unread_total`, alert "Bank SMS going unread").
- **No SMS is sent in.** `POST /v1/captures/report`, from app versions that offered it, answers 410 and reads nothing.
- **Admin** (needs `ADMIN_TOKEN`, as `Authorization: Bearer …`; every call is logged):
  - `GET /admin/jobs?queue=push|reminders|cleanup&state=failed` lists background jobs, `POST /admin/jobs/:queue/:id/retry` runs one again.
  - `GET /admin/users/:id`: one account at a glance (sign-ins, sessions, devices, synced records, groups and balances).
- **CI**: `.github/workflows/ci.yml` runs the typecheck, the tests (as `make test` does) and `npm audit` on every push,
  and builds the website. Dependabot (`.github/dependabot.yml`) opens weekly update pull requests.

## Observability

- **Metrics** (`prom-client`): the API serves `/metrics`, the worker serves its own on `METRICS_PORT` (9464, never
  published). With `METRICS_TOKEN` set both need `Authorization: Bearer <token>`; without one the API's is open in
  development and off in production. Names start `veyamoney_`:
  - `http_requests_total` / `http_request_duration_seconds` by method, route pattern (never real ids) and status
  - `db_pool_connections` (total, idle, waiting), `queue_jobs` (waiting, delayed, active, failed per queue)
  - `wren_requests_total` (answered, declined, error), `wren_tokens_total` (input, output)
  - `push_notifications_total`, `jobs_total`, `reminders_queued_total`, plus Node's own (memory, CPU, event loop lag)
  - `sms_unread_total` (bank, reason, words: builtin, current or older)
- **Locally**: `make observe` starts everything plus Prometheus, Loki, Alloy and Grafana, and opens the
  "Veya Money" dashboard on http://localhost:3001: requests, slow routes, errors, connections, queues, pushes,
  Wren, memory, and the API's and worker's logs (errors and warnings on their own). It sets `LOG_PRETTY=false`
  so logs reach Loki as JSON; `make up` brings readable logs back. Config in `ops/observability/`.
- **Live**: Grafana Cloud. `ops/grafana-cloud/config.alloy` runs Grafana Alloy next to the API and worker to send the
  same metrics and logs; its header lists the environment variables. Import
  `ops/observability/grafana/dashboards/veyamoney.json` into Grafana Cloud for the same dashboard.
- **Alerts**: `make observe` loads Grafana-managed rules from `ops/observability/grafana/provisioning/alerting/`
  (Alerting › Alert rules, folder "Veya Money"): 5xx share over 1%, p95 over 1 s (Wren left out), failing jobs,
  failed jobs waiting, requests waiting for a Postgres connection, Wren errors, API or worker down, event loop lag.
  Each says what to look at. Locally they notify no one (an email placeholder, no SMTP). For Grafana Cloud,
  `ops/grafana-cloud/alert-rules.yaml` has the same rules in Prometheus format: Alerting › Alert rules › More ›
  Import to Grafana-managed rules (or `mimirtool rules load`, see the file's header), then add a contact point.
  Uptime: Grafana Cloud › Testing & synthetics › Synthetics › add an HTTP check on `https://<api>/health` every
  minute (it answers 503 when Postgres or Redis is down).
- **Errors** (Sentry, `@sentry/node`): off until `SENTRY_DSN` is set (also `SENTRY_ENVIRONMENT`, `SENTRY_RELEASE`,
  `SENTRY_TRACES_SAMPLE_RATE`, default 0 = errors only). `src/instrument.ts` and `src/worker/instrument.ts` load
  first (`node --import`, in the npm scripts and the Dockerfile). The API reports 5xx only (not 4xx), tagged with the
  request id, route pattern and user id; the worker reports jobs that ran out of retries (queue, job name,
  attempts). `src/lib/sentry.ts` strips bodies, headers, cookies, query strings and Prisma's query arguments, and
  collects no PII; both processes flush on shutdown.

## Production

`make image` builds the `prod` image (compiled JS, runtime deps only, runs as `node`). Run the `migrate` target of the same Dockerfile before each release.

Set:
- `NODE_ENV=production`. The API refuses to start with the development `JWT_SECRET`, `CORS_ORIGIN=*`,
  `DEV_SIGN_IN` on (leave it unset or `false`), or the local storage keys.
- a real `JWT_SECRET` (`openssl rand -hex 32`) and an `ADMIN_TOKEN` (the same way) if you want /admin
- a `SEAL_KEY` (the same way), set once and never changed: it keeps Apple's refresh tokens readable when
  `JWT_SECRET` is rotated, so deleting an account can still revoke Sign in with Apple
- real S3 in ap-south-1 (leave `S3_ENDPOINT` unset)
- the Apple keys (Sign in with Apple, APNs), `GOOGLE_CLIENT_IDS`, `ANTHROPIC_API_KEY`, `APP_LINK_DOMAIN`, `APP_STORE_URL`
- `DB_POOL_SIZE` to suit the database plan (the API and the worker each keep a pool)
- leave `CORS_ORIGIN` empty (the app doesn't need it)

Run `node --import ./dist/worker/instrument.js dist/worker/index.js` as a second process (health check off).
Set `SENTRY_DSN` (and `GIT_SHA` or `SENTRY_RELEASE`) on both for error reports.
