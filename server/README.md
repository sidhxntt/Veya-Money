# Finance backend

The API behind the Finance iOS app. It handles accounts (phone OTP and Sign in with Apple), sync of your personal data across devices, shared groups (expenses, splits, balances, settle-ups and invites), push notifications, receipt uploads and Finance AI.

**What's left** (keys you need to add, the app wiring, going live) is all in [TODO.md](TODO.md).

Stack: Node 22, Express 5, TypeScript, Prisma 7 and Postgres 16. BullMQ on Redis runs the jobs, MinIO stands in for S3 locally, and APNs sends push.

## Where the logic lives: the app is frontend-heavy

Most of the product runs on the phone. The iOS app is about 30,000 lines of Swift; this backend is about 2,000 lines of TypeScript (Nov 2026).

**On the phone:**
- Reading money: SMS, Apple Pay and screenshot parsing, categories, rules, the review queue.
- All money-plan maths: safe to spend, buckets, the 10 plan styles, goal schedules, debt payoff, sinking funds.
- The Invest tab's risk profile and asset split.
- Insights, statements, and how splits and balances are shown.
- The everyday Finance AI answers, plus all the UI and animation.

**On the server:**
- Accounts and sessions.
- Syncing personal data as records it mostly doesn't interpret.
- Groups: the only place with real shared logic (balances, settle-ups, invites), because several people need one source of truth.
- Push and reminders, receipt storage, and passing open questions to Claude.

**Why it's built this way:**
- Fast, and works offline.
- Private: SMS and transaction details never leave the device, which keeps DPDP Act exposure small and trust high.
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
make logs      # API + worker logs (OTP codes are printed here)
```

| What | Where |
|---|---|
| API | http://localhost:3000 (`/health` to check) |
| MinIO console | http://localhost:9001 (finance / finance-secret) |
| Postgres | localhost:5432 (finance / finance, db `finance`) |
| Redis | localhost:6379 |
| Adminer (`make tools`) | http://localhost:8080 |

To sign in from the simulator, use **+91 98765 43210** with code **123456**. That's `OTP_DEV_CODE`; any number works with it outside production. The app's sign-in buttons use this demo account for now.

The seed gives the demo account everything the app shows: about 100 payments across five months, bills, subscriptions, budgets, goals, rules, the money plan, contacts and ten shared groups. It lives in `prisma/seed-data.json` (money in paise, ids as the app made them). To change the demo data, change it in the app, then `make seed-export` writes the account back to that file. `make reset` brings it back to the file.

Other commands are listed by `make help`: `make test`, `make migration name=…`, `make seed`, `make seed-export`, `make reset` (wipes all data), `make psql`, `make deps` (after changing package.json).

**On a real iPhone**, the phone can't reach `localhost`. Point the app at `http://<your-mac-LAN-IP>:3000`, and start with `S3_PUBLIC_ENDPOINT=http://<your-mac-LAN-IP>:9000 make up` so receipt upload links work too.

## What runs

- **migrate** generates the Prisma client and runs `prisma migrate deploy`, then exits. The API and worker wait for it.
- **api** runs `tsx watch`. Your source is mounted in, so saving a file restarts it.
- **worker** runs BullMQ jobs:
  - `push` sends through APNs. Without APNs keys it only logs the push.
  - `reminders` runs daily at 09:00 IST and pushes for unpaid bills and EMIs due today or in 3 days.
  - `cleanup` runs daily at 03:30 IST. It deletes sign-in codes a day after they expire, `Idempotency-Key` replies after 24 hours, expired sessions, and invites a week after they expire.
- **postgres**, **redis**, **minio** (plus **minio-init**, which makes the `finance-receipts` bucket).

## Conventions

- **Money is integer paise everywhere**: ₹1,234.50 is `123450`. The server never stores rupees as floats.
- **The client makes the ids** (UUIDs) for groups, members, expenses and settlements. Creating the same id twice returns what's there, so an offline phone can retry safely.
- **`Idempotency-Key` header**: on any write, the first response is stored for 24 hours and replayed for repeats.
- **Errors** always look like `{ "error": { "code", "message", "details?" } }`. The `message` is written to show the user as-is.
- **Auth**: a 15-minute access token (`Authorization: Bearer …`) plus a 60-day refresh token.
  - Refresh tokens rotate. Reusing an old one signs out every device.
  - Logging out or deleting the account cuts access off at once.

## Endpoints

All `/v1` routes except `/v1/auth/*` need a bearer token.

**Auth**
- `POST /v1/auth/otp/request` `{phone}`: sends a code. Limit: 5 per hour per number.
- `POST /v1/auth/otp/verify` `{phone, code, name?, deviceName?}` → `{accessToken, refreshToken, expiresIn, user, isNew}`
- `POST /v1/auth/apple` `{identityToken, authorizationCode?, nonce?, name?}`: same response.
  - `nonce` is the raw value whose SHA-256 the app put in the Apple request.
  - `authorizationCode` is swapped for Apple's refresh token (kept encrypted) so it can be revoked on delete.
- `POST /v1/auth/google` `{idToken}`: same response. Needs `GOOGLE_CLIENT_IDS`.
- A phone number is optional. `user.needsPhone` is true while the account has none; the app may offer to add one but never has to.
- `POST /v1/auth/refresh` `{refreshToken}` → a new pair.
- `POST /v1/auth/logout` `{deviceToken?}`

**Me**
- `GET /v1/me`
- `PATCH /v1/me` `{name?, upi?, gender?}`: name and UPI are copied into every group you're in.
- `POST /v1/me/phone/request` `{phone}`, then `POST /v1/me/phone/verify` `{phone, code}`: adds a verified number (optional). A number already on another account gets `409 phone_in_use`.
- `DELETE /v1/me`: deletes the account, its receipt photos, and revokes Sign in with Apple.
  - In groups you stay as "Deleted user" (role `deleted`) so the history and balances stay correct. Nobody can join as you through an invite.
  - Groups you owned pass to their longest-standing member with the app.

**Personal sync** (transactions, bills, subscriptions, EMIs, income, budgets, goals, rules, recurring, lent, savings, contacts (`person`), plan, settings)
- `GET /v1/sync/pull?since=<cursor>` → `{changes, cursor, hasMore}`. Keep the cursor, and repeat while `hasMore`.
- `POST /v1/sync/push` `{changes:[{entity, id, op:"upsert"|"delete", data?, baseVersion?}]}` → `{applied, conflicts}`
  - Each entity checks only the fields the server relies on. Anything extra is stored as sent, so the app can add fields without a deploy.
  - A stale `baseVersion` comes back in `conflicts` with the server's copy.

**Groups**
- `GET /v1/groups`: yours, with your net in each.
- `POST /v1/groups` `{id, myMemberId, name, members:[{id,name,phone?,upi?,role?,extra?}], tripMode?, simplifyDebts?, extra?, myExtra?, …}`
  - Member `role` is `member`, `guest` (someone outside your contacts, for one expense) or `kitty` (the group's shared pot). The server also sets `owner` and `deleted`.
  - `extra` on groups, members, expenses and settlements is the app's own JSON (card subtitle, which contact a member is, payment breakdowns, the kind and day of a settle-up). The server stores and returns it without reading it; up to 20 KB.
  - `method` on expenses and settlements is free text up to 30 characters (UPI, Cash, GPay…).
- `GET`, `PATCH`, `DELETE /v1/groups/:id`. Only the owner can delete.
- `POST /v1/groups/:id/members`, `PATCH`/`DELETE /v1/groups/:id/members/:memberId`, `POST /v1/groups/:id/leave`
  - Removing a member or leaving needs their balance at ₹0.
  - Nobody else can remove the owner. When the owner leaves, the longest-standing member with the app becomes the owner.
  - People who have left can't be in new expenses or settle-ups, but old expenses with them can still be edited.
- `GET /v1/groups/:id/expenses?before=YYYY-MM-DD`
- `POST /v1/groups/:id/expenses` `{id, title, amount, spentOn, payers:[{memberId,amount}], splits:[{memberId,amount}], …}`
  - Payers and splits must each add up to the amount.
- `PATCH /v1/groups/:id/expenses/:eid` (send `baseVersion`; a 409 includes the server's copy), `DELETE` the same path.
- `POST /v1/groups/:id/settlements` `{id, fromMember, toMember, amount, method?}`, `DELETE /v1/groups/:id/settlements/:sid`
- `GET /v1/groups/:id/balances` → each member's net and who pays whom (simplified if the group has that on).
- `GET /v1/groups/:id/changes?since=<cursor>`: everything that changed in the group, for offline sync.
- `GET /v1/groups/:id/activity`

**Invites**
- `POST /v1/groups/:id/invites` → `{code, link: "finance://invite/CODE"}`. Valid for 14 days.
- `GET /v1/invites/:code`: group name and members, with who's unclaimed. The kitty and deleted accounts aren't listed.
- `POST /v1/invites/:code/accept` `{memberId?}`: claim an existing member ("I'm Rohan") or join as someone new. A claimed guest becomes a member.

**Other**
- `POST /v1/devices` `{token, environment: "sandbox"|"production"}`, `DELETE /v1/devices/:token`
- `POST /v1/devices/test` (not in production): sends yourself a push.
- `POST /v1/upi/verify` `{upi}` → `{valid, verified, name}`. Only checks the format until a provider is set.
- **Public, no sign-in:**
  - `GET /invite/:code`: the page people without the app see.
  - `GET /.well-known/apple-app-site-association`: lets iOS open invite links in the app.
- `POST /v1/uploads` `{contentType}` → `{key, uploadUrl}`. PUT the file to `uploadUrl` and save `key` on the expense.
- `GET /v1/uploads/url?key=`: a 1-hour link to view a receipt. Works for your own receipts or ones in your groups.
- `POST /v1/ai/chat` `{messages, context?}` → `{reply, actions}`.
  - `actions` are screens Claude offers a button for (`openGoals`, `openInvest`, …).
  - `POST /v1/ai/chat/stream` is the same but streamed: `event: text` many times, then `event: done` with the actions.
  - Needs `ANTHROPIC_API_KEY`. Limit: 60 per hour per user.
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

`make test` runs the integration tests in Docker against a separate `finance_test` database, rebuilt from the migrations on every run. They cover:
- auth, refresh rotation and reuse lockout
- sync and conflicts, idempotent replay
- groups, splits and balances, invites
- settling up and leaving, account deletion
- uploads and reminders
- daily cleanup, receipts removed on account deletion, group ownership hand-over

To run them outside Docker: `DATABASE_URL=postgres://finance:finance@localhost:5432/finance_test npm test`

## Production

`make image` builds the `prod` image (compiled JS, runtime deps only, runs as `node`). Run the `migrate` target of the same Dockerfile before each release.

Set:
- `NODE_ENV=production` (this turns off `OTP_DEV_CODE`)
- a real `JWT_SECRET`
- `OTP_PROVIDER=msg91` with its keys
- real S3 in ap-south-1 (leave `S3_ENDPOINT` unset)
- the APNs keys and `ANTHROPIC_API_KEY`

Run `node dist/worker/index.js` as a second process.
