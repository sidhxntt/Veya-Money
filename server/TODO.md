# Finance: what's left

The backend skeleton is complete and tested (`make test`). Everything below is what remains. Tags like
`TODO(apple-key)` match comments in the code, so `grep -rn "TODO(" src` finds each spot.

## 1. Needs from you (accounts and keys)

Each item works without the key and turns on once it's set in `.env` (then `docker compose restart api worker`).

- [ ] **Anthropic API key** → `ANTHROPIC_API_KEY`. Turns on `/v1/ai/chat` and `/v1/ai/chat/stream`.
- [ ] **Apple Developer: App ID `com.invytt.finance`**
  - [ ] Turn on the *Sign in with Apple* capability.
  - [ ] Turn on the *Push Notifications* capability.
- [ ] **Sign in with Apple key** (.p8, under Keys) `TODO(apple-key)`
  - Fill in `APPLE_SIGNIN_KEY_ID` and `APPLE_SIGNIN_KEY_PATH=/app/secrets/AuthKey_….p8`. `APPLE_TEAM_ID` is already `NQ55M2U74M`.
  - Without it, sign-in works, but Apple's token can't be revoked when an account is deleted. That's App Store rule 5.1.1(v).
- [ ] **APNs key** (.p8, under Keys) → `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_KEY_PATH`. Test it with `POST /v1/devices/test`.
- [ ] **Google sign-in** `TODO(google)`
  - Create an iOS OAuth client in Google Cloud Console and put its id in `GOOGLE_CLIENT_IDS`.
  - Or decide to drop the "Continue with Google" button.
- [ ] **SMS for OTP** `TODO(sms)`
  - [ ] A MSG91 account → `MSG91_AUTH_KEY` and `MSG91_TEMPLATE_ID`, then `OTP_PROVIDER=msg91`.
  - [ ] **DLT registration** of your business (entity) and the OTP template. TRAI requires this for business SMS in India, and approval takes days, so start early.
- [ ] **A domain for invite links** `TODO(domain)` → `APP_LINK_DOMAIN`. It must serve `/invite/*` and `/.well-known/apple-app-site-association` over https; the API already serves both.
- [ ] **UPI name check provider** `TODO(upi-provider)` (optional): for example Razorpay, Cashfree or Decentro VPA validation.

## 2. Backend: left as TODOs in the code

Everything that doesn't need an outside service is built and tested. What's left here only matters
once the matching integration from section 1 is on.

- [ ] `TODO(link-accounts)` (with Apple or Google sign-in):
  - Today, a phone account that later taps Apple or Google sign-in ends up with a second account.
  - Add `POST /v1/me/link/apple` and `/v1/me/link/google` to attach the sign-in to the current account instead.
- [ ] `TODO(account-merge)`: adding a number that's already on another account returns `409 phone_in_use`. Offer to merge the two accounts instead.
- [ ] `TODO(apple-nonce)`: set `APPLE_REQUIRE_NONCE=true` once the app sends a nonce with every Apple sign-in.
- [ ] `TODO(upi-provider)`: return the account holder's name from `/v1/upi/verify`.
- [ ] `TODO(app-store)`: set `APP_STORE_URL` so the invite page can link to the App Store.
- [ ] **Finance AI usage cap** (with the Anthropic key): limit tokens per user per day, not just requests per hour, and log how many tokens each request uses.

## 3. iOS app: what's left to connect

Already wired: the API client (base URL per build, bearer token, refresh on 401), the session in the
Keychain, the profile (`PATCH /v1/me`), delete account, personal sync and group sync. All the app's data
loads from the backend; there's no sample data in the app any more.

A phone number is optional. Apple and Google sign-in don't ask for one, and `user.needsPhone` is only
there if the app wants to offer adding a number later (`/v1/me/phone/request` and `/verify`).

- [ ] **Sign in with Apple** (AuthenticationServices), once the key is in:
  - Make a random nonce and send its SHA-256 in the request.
  - Post `identityToken`, `authorizationCode`, the raw `nonce` and the name (first time only) to `/v1/auth/apple`.
  - Add the capability to `project.yml` (entitlement `com.apple.developer.applesignin`).
  - Until then, both sign-in buttons use the demo phone account.
- [ ] **Google sign-in** (GoogleSignIn SDK): post `idToken` to `/v1/auth/google`. Or remove the button.
- [ ] **Log out:** call `POST /v1/auth/logout` (with the device token) before clearing the Keychain.
- [ ] **Idempotency-Key** on writes, so a retry after a dropped connection can't apply twice.
- [ ] **Sync polish:**
  - Pull personal records from a stored cursor instead of a full pull every launch.
  - Send `baseVersion` and show a toast on a conflict (today the last write wins).
- [ ] **Invites**
  - Share `url` (or `link` until there's a domain).
  - Handle `finance://invite/CODE` and `https://<domain>/invite/CODE` (Associated Domains entitlement `applinks:<domain>`).
  - Show `GET /v1/invites/:code` as a preview, then `POST …/accept`.
- [ ] **Push** (once the APNs key is in)
  - Ask for permission, `registerForRemoteNotifications`, then `POST /v1/devices` (`environment: sandbox` for debug builds).
  - Open the `link` in the payload.
  - Add the `aps-environment` entitlement.
- [ ] **Receipts:** `POST /v1/uploads` → PUT the photo to `uploadUrl` → save `key` on the expense. To view one, `GET /v1/uploads/url?key=`.
- [ ] **Finance AI** (once the Anthropic key is in)
  - Send open-ended questions to `/v1/ai/chat/stream` with a compact `context` (this month by category, plan, goals, bills due; never raw SMS).
  - Show the `actions` as buttons. Add an `openInvest` case to `AIAction`.
  - Keep the on-device answers when offline or when the server returns 503.
  - Add a line to the privacy policy saying a summary of your month is sent to Anthropic.

## 4. Going live (parked)

- [ ] Hosting for the API and worker, managed Postgres and Redis, and S3 in ap-south-1. Set `NODE_ENV=production` and a real `JWT_SECRET`.
- [ ] Domain and https, backups, error tracking, uptime alerts, and tests on GitHub Actions.
- [ ] Run the migration drift check in the README once.
- [ ] Terms and privacy policy covering SMS reading, Anthropic, and the DPDP Act.
