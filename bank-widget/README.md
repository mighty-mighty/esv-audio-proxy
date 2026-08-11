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

### Step 4 — Create the iPhone Shortcut (no Mac, no code)

On your iPhone, open the **Shortcuts** app:

1. Tap **+** to create a new shortcut.
2. Add the action **Get Contents of URL** and set the URL to:
   ```
   https://YOUR-URL/balances?key=YOUR_PROXY_SECRET&format=text&fresh=1
   ```
   (Leave Method as GET. Drop `&fresh=1` if you'd rather get an instant
   cached answer than a ~5-second live fetch from the bank.)
3. Add the action **Show Result** and set its input to the
   **Contents of URL** variable from the previous step.
4. Rename the shortcut to **Balances** (tap the title at the top).

Ways to trigger it:
- Say **"Hey Siri, Balances"** — Siri reads the balances aloud.
- Shortcut icon on the home screen (share sheet → **Add to Home Screen**).
- **Back Tap**: Settings → Accessibility → Touch → Back Tap → assign the
  shortcut to double-tap.
- It also runs from an Apple Watch (enable "Show on Apple Watch" in the
  shortcut's settings).

Sample output:

```
Checking ••1234: $2,415.62
Savings ••5678: $10,250.00
Updated 5:40 PM, Aug 11
```

Times are Central Time by default; set the `TIMEZONE` env var (IANA name,
e.g. `America/New_York`) to change.

---

### Optional — the native home-screen widget app (Mac + Xcode)

The Shortcut above needs a tap; a true widget shows balances passively on
the home screen. If you want that too, it uses the same server:

One-time Mac setup: install Xcode from the App Store, and enroll in the
[Apple Developer Program](https://developer.apple.com/programs/enroll/)
($99/yr — lets installed builds last a year and enables TestFlight).

**Path A — generated project (recommended):**

```bash
brew install xcodegen
git clone https://github.com/mighty-mighty/esv-audio-proxy
cd esv-audio-proxy && git checkout claude/ios-widget-bank-balances-o826it
cd bank-widget/ios && xcodegen && open Balances.xcodeproj
```

Then in Xcode: select the project → each target → Signing & Capabilities →
choose your **Team** (both targets), plug in your iPhone, press **Run**.
That's the whole build. (If Xcode complains the bundle ID is taken,
change `com.mightymighty.balances` in `project.yml`, re-run `xcodegen`.)

**Path B — manual project creation** (if you'd rather not install
xcodegen): create an iOS App named `Balances` (SwiftUI) plus a Widget
Extension target `BalancesWidget` (uncheck "Include Configuration App
Intent"), delete the template Swift files, drag in the files from
`bank-widget/ios/` — with `Shared/BalanceClient.swift` added to **both**
targets — and add the App Group `group.com.mightymighty.balances` to both
targets under Signing & Capabilities.

**Then:** open the app on your phone, enter your Railway URL and
`PROXY_SECRET`, tap **Save & Test**. Long-press the home screen → **+** →
add the "Bank Balances" widget.

---

## Server endpoints

| Endpoint | Auth | Purpose |
|---|---|---|
| `GET /health` | none | health check |
| `GET /link?key=…` | secret | one-time Plaid Link page |
| `GET /balances?key=…` | secret | cached balances JSON |
| `GET /balances?key=…&fresh=1` | secret | force live fetch from the bank |
| `GET /balances?key=…&format=text` | secret | plain text (for Shortcuts/Siri) |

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
