# Bank Balance Widget

An iOS home-screen widget showing your Avadian Credit Union balances,
backed by Plaid and a small Flask proxy (same pattern as the ESV audio
proxy in this repo).

```
Avadian CU → Plaid → Flask proxy (Railway) → iOS widget
```

The proxy holds the Plaid credentials and caches balances (default 4h);
the widget refreshes from the cache roughly every 30 minutes, and
pull-to-refresh in the app forces a live fetch from the bank.

---

## Your checklist

### Step 1 — Plaid account (can be done from your phone)

1. Sign up at [dashboard.plaid.com](https://dashboard.plaid.com) (free trial plan).
2. In the dashboard, note your **client_id** and your **Production secret**
   (Team Settings → Keys). If production access needs approval, request it —
   use case: "personal finance app for my own accounts."
3. That's it — the bank login itself happens later, in Step 4.

### Step 2 — Deploy the proxy to Railway

1. In Railway: **New Project → Deploy from GitHub repo** → this repo.
2. In the service settings, set **Root Directory** to `bank-widget/server`.
3. Add environment variables:
   - `PLAID_CLIENT_ID` — from Step 1
   - `PLAID_SECRET` — from Step 1
   - `PROXY_SECRET` — any long random string (e.g. run `openssl rand -hex 24`);
     you'll enter this same value in the iOS app
   - `DATA_DIR` — `/data` (and attach a **Railway volume** mounted at `/data`
     so the Plaid token survives restarts)
4. **Settings → Networking → Generate Domain**, note the URL.
5. Sanity check: `https://YOUR-URL/health` should return `{"status": "healthy"}`.

### Step 3 — Link Avadian (one time, from any browser)

Open `https://YOUR-URL/link?key=YOUR_PROXY_SECRET`, tap **Connect bank
account**, search for Avadian Credit Union, and log in. Only Plaid sees
your credentials. When it says "Linked!", verify with:

```
https://YOUR-URL/balances?key=YOUR_PROXY_SECRET
```

You should see JSON with your accounts.

### Step 4 — Build the iOS app (Mac + Xcode required)

1. In Xcode: **File → New → Project → iOS App**. Name: `Balances`,
   interface SwiftUI, language Swift. Bundle ID e.g.
   `com.mightymighty.balances`.
2. **File → New → Target → Widget Extension**. Name: `BalancesWidget`.
   Uncheck "Include Configuration App Intent". Don't activate the scheme
   prompt if unsure — either is fine.
3. Delete the template Swift files Xcode generated in both targets
   (keep `Info.plist` and asset catalogs), then drag in the files from
   `bank-widget/ios/`:
   - `Balances/BalancesApp.swift`, `Balances/ContentView.swift` → app target
   - `BalancesWidget/BalancesWidget.swift` → widget target
   - `Shared/BalanceClient.swift` → **check BOTH targets** in the File
     Inspector's Target Membership panel
4. **App Groups** (this is how the app shares your server settings with
   the widget): select the project → each target → Signing & Capabilities →
   **+ Capability → App Groups** → add `group.com.mightymighty.balances`
   to **both** targets. If you use a different group name, update
   `AppGroup.id` in `BalanceClient.swift` to match.
5. Set your signing team on both targets, plug in your iPhone, and Run.
6. In the app, enter your Railway URL and `PROXY_SECRET`, tap
   **Save & Test**. Then long-press your home screen → add the
   "Bank Balances" widget.

> Free Apple ID note: apps signed with a free personal team expire after
> 7 days and need re-running from Xcode. A paid Apple Developer account
> ($99/yr) extends this to a year.

---

## Server endpoints

| Endpoint | Auth | Purpose |
|---|---|---|
| `GET /health` | none | health check |
| `GET /link?key=…` | secret | one-time Plaid Link page |
| `GET /balances?key=…` | secret | cached balances JSON |
| `GET /balances?key=…&fresh=1` | secret | force live fetch from the bank |

Config knobs (env vars): `CACHE_TTL_SECONDS` (default 14400 = 4h),
`PLAID_ENV` (`production` or `sandbox`), `PLAID_ACCESS_TOKEN` (optional —
set this to skip the volume and keep the token in env vars instead).

## Local development

```bash
cd bank-widget/server
pip install -r requirements.txt
PLAID_ENV=sandbox PLAID_CLIENT_ID=... PLAID_SECRET=... PROXY_SECRET=test \
  python app.py
# http://localhost:8081/link?key=test  (sandbox login: user_good / pass_good)
```
